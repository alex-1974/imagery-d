module review.closed_delivery;
import raster.owned_resource : OwnedByteResource, tryAdoptMallocResource;
import raster.backing : RasterLease;
import raster.import_owned : tryImportOwnedRaster, OwnedRasterImportError,
    OwnedRasterResourceDisposition;
import raster.byte_layout : PlaneByteLayout;
import raster.region : Region2D;
import core.stdc.stdlib : malloc, free;
import std.algorithm.mutation : move;
import std.exception : enforce;
extern(C) void watch_payload(void*, size_t) nothrow @nogc;
extern(C) size_t payload_frees(size_t) nothrow @nogc;

struct Pixel { ubyte r, g, b, a; }
enum payloadBytes = 16 * Pixel.sizeof;

// Fresh storage only. No accepting or claiming uniqueness of foreign leases.
RasterLease!Pixel fresh(size_t tag, ubyte value) {
    void* p = malloc(payloadBytes);
    enforce(p !is null);
    watch_payload(p, tag);
    auto pixels = (cast(Pixel*)p)[0 .. 16];
    pixels[] = Pixel(value, 2, 3, 255);
    OwnedByteResource resource;
    enforce(tryAdoptMallocResource(p, payloadBytes, resource));
    RasterLease!Pixel lease;
    const PlaneByteLayout[1] layout = [PlaneByteLayout(0, 4 * Pixel.sizeof, Pixel.sizeof)];
    auto result = tryImportOwnedRaster!Pixel(resource, layout[], Region2D(0, 0, 4, 4), lease);
    enforce(result.ok);
    enforce(result.resourceDisposition == OwnedRasterResourceDisposition.transferredToLease);
    enforce(!resource.ownsResource);
    return lease;
}

// Stable metadata storage; caller MUST outlive handles. Not a general safe API.
// Tracks known participants only, never raster's backing/reference count.
private struct Record {
    RasterLease!Pixel cache;
    bool cached;
    uint subscribers;
    size_t charge;
    void maybeRefund() nothrow @nogc {
        if (!cached && subscribers == 0) charge = 0;
    }
}
struct Delivery {
private:
    RasterLease!Pixel lease;
    Record* record;
    uint bit;
public:
    @disable this(this);
    ~this() nothrow @nogc { close(); }
    bool close() nothrow @nogc {
        if (record is null) return false;
        auto r = record;
        auto b = bit;
        record = null;
        bit = 0;
        lease = RasterLease!Pixel.init; // release actual owner first
        r.subscribers &= ~b;
        r.maybeRefund();
        return true;
    }
    bool read(size_t x, size_t y, out Pixel pixel) @safe nothrow @nogc {
        pixel = Pixel.init;
        if (record is null) return false;
        scope auto v = lease.view();
        return v.trySample(0, x, y, pixel);
    }
}
struct Registry {
private:
    Record[3] records;
public:
    @disable this(this);
    bool produce(size_t slot, size_t tag, ubyte value) {
        if (slot >= records.length || records[slot].charge != 0) return false;
        auto r = &records[slot];
        r.cache = fresh(tag, value);
        r.cached = true;
        r.charge = payloadBytes;
        return true;
    }
    bool deliver(size_t slot, uint subscriber, ref Delivery output) {
        if (output.record !is null || slot >= records.length || subscriber >= 2) return false;
        auto r = &records[slot];
        const uint bit = 1u << subscriber;
        if (!r.cached || (r.subscribers & bit)) return false;
        output.lease = r.cache;
        output.record = r;
        output.bit = bit;
        r.subscribers |= bit;
        return true;
    }
    bool evict(size_t slot) nothrow @nogc {
        if (slot >= records.length || !records[slot].cached) return false;
        auto r = &records[slot];
        r.cache = RasterLease!Pixel.init;
        r.cached = false;
        r.maybeRefund();
        return true;
    }
    void evictAll() nothrow @nogc { foreach(i; 0 .. records.length) evict(i); }
    size_t charged() const nothrow @nogc {
        size_t bytes;
        foreach(ref r; records) bytes += r.charge;
        return bytes;
    }
    ~this() nothrow @nogc { evictAll(); }
}

void checkPixels(ref Delivery h, ubyte expected) {
    foreach(y; 0 .. 4) foreach(x; 0 .. 4) {
        Pixel p;
        enforce(h.read(x, y, p));
        enforce(p == Pixel(expected, 2, 3, 255));
    }
}

void closedTrace() {
    Registry registry; // stable accounting metadata outlives all deliveries
    Delivery first, second;
    enforce(registry.produce(0, 0, 10));
    enforce(registry.deliver(0, 0, first));
    enforce(registry.deliver(0, 1, second));
    enforce(!registry.deliver(0, 0, first)); // occupied target
    enforce(registry.charged == payloadBytes && payload_frees(0) == 0);
    enforce(registry.evict(0));
    enforce(!registry.evict(0));
    enforce(!registry.produce(0, 1, 20)); // still-live generation
    checkPixels(first, 10); checkPixels(second, 10);
    enforce(registry.produce(1, 1, 20)); // independent B
    {
        Delivery b;
        enforce(registry.deliver(1, 0, b));
        registry.evictAll(); // cache owners vanish; both generations survive
        enforce(registry.charged == 2 * payloadBytes);
        enforce(payload_frees(0) == 0 && payload_frees(1) == 0);
        enforce(first.close());
        enforce(!first.close());
        enforce(registry.charged == 2 * payloadBytes && payload_frees(0) == 0);
        auto moved = move(second);
        enforce(!second.close());
        checkPixels(moved, 10); checkPixels(b, 20);
        enforce(moved.close());
        enforce(registry.charged == payloadBytes && payload_frees(0) == 1);
    } // B final subscriber destructor
    enforce(registry.charged == 0 && payload_frees(1) == 1);
    enforce(registry.produce(0, 2, 30));
    enforce(registry.evict(0));
    enforce(registry.charged == 0 && payload_frees(2) == 1);
}

void foreignAliasCounterexample() {
    auto controlled = fresh(3, 40);
    auto unregistered = controlled; // public copy invisible to accounting
    {
        bool writable;
        scope auto w = unregistered.tryWritableView(writable);
        enforce(writable); // available even while another owner exists
        enforce(w.trySetSample(0, 0, 0, Pixel(77, 2, 3, 255)));
        scope auto v = controlled.view();
        Pixel p;
        enforce(v.trySample(0, 0, 0, p) && p.r == 77);
    }
    controlled = RasterLease!Pixel.init;
    enforce(payload_frees(3) == 0); // "last known owner" was NOT last owner
    {
        Pixel p;
        scope auto v = unregistered.view();
        enforce(v.trySample(0, 0, 0, p) && p.r == 77);
    }
    unregistered = RasterLease!Pixel.init;
    enforce(payload_frees(3) == 1);
}

void precommitFailure() {
    void* p = malloc(payloadBytes);
    enforce(p !is null);
    watch_payload(p, 4);
    {
        OwnedByteResource resource;
        enforce(tryAdoptMallocResource(p, payloadBytes, resource));
        RasterLease!Pixel lease;
        const PlaneByteLayout[1] bad = [PlaneByteLayout(payloadBytes + 1, 16, 4)];
        auto result = tryImportOwnedRaster!Pixel(resource, bad[], Region2D(0, 0, 4, 4), lease);
        enforce(!result.ok && result.error == OwnedRasterImportError.invalidPlaneLayout);
        enforce(result.resourceDisposition == OwnedRasterResourceDisposition.unchanged);
        enforce(resource.ownsResource && lease.view().planeCount == 0);
        enforce(payload_frees(4) == 0);
    }
    enforce(payload_frees(4) == 1);
}

void occupiedAndEmpty() {
    Delivery empty;
    Pixel pixel;
    enforce(!empty.read(0, 0, pixel) && !empty.close());
    auto existing = fresh(5, 50);
    void* p = malloc(payloadBytes);
    enforce(p !is null);
    watch_payload(p, 6);
    {
        OwnedByteResource candidate;
        enforce(tryAdoptMallocResource(p, payloadBytes, candidate));
        enforce(!tryAdoptMallocResource(null, 99, candidate));
        enforce(candidate.ownsResource && candidate.byteLength == payloadBytes);
        const PlaneByteLayout[1] layout = [PlaneByteLayout(0, 16, 4)];
        auto result = tryImportOwnedRaster!Pixel(candidate, layout[], Region2D(0, 0, 4, 4), existing);
        enforce(!result.ok && result.error == OwnedRasterImportError.outputLeaseNotEmpty);
        enforce(result.resourceDisposition == OwnedRasterResourceDisposition.unchanged);
        enforce(candidate.ownsResource);
        scope auto v = existing.view();
        enforce(v.trySample(0, 0, 0, pixel) && pixel.r == 50);
        enforce(payload_frees(5) == 0 && payload_frees(6) == 0);
    }
    enforce(payload_frees(6) == 1 && payload_frees(5) == 0);
    existing = RasterLease!Pixel.init;
    enforce(payload_frees(5) == 1);
}

void emptyGeometryStillOwns() {
    void* p = malloc(payloadBytes);
    enforce(p !is null);
    watch_payload(p, 7);
    OwnedByteResource resource;
    enforce(tryAdoptMallocResource(p, payloadBytes, resource));
    RasterLease!Pixel lease;
    const PlaneByteLayout[1] layout = [PlaneByteLayout(0, 16, 4)];
    auto result = tryImportOwnedRaster!Pixel(resource, layout[], Region2D(0, 0, 0, 0), lease);
    enforce(result.ok);
    enforce(lease.view().empty && lease.view().planeCount == 1);
    enforce(payload_frees(7) == 0); // empty geometry does NOT mean no resource
    lease = RasterLease!Pixel.init;
    enforce(payload_frees(7) == 1);
}
