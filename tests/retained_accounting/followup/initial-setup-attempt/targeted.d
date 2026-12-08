module targeted;
import owned_generation_delivery;
import owned_payload_budget;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import color : SRgba8;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import std.stdio : writeln;
extern(C) void watch_payload(void*,size_t) nothrow @nogc;
extern(C) size_t payload_frees(size_t) nothrow @nogc;
private size_t frees(size_t tag) @trusted { enforce(tag<32);return payload_frees(tag); }
private RasterLease!SRgba8 fresh(size_t tag, size_t side=4) @trusted {
    size_t bytes = side*side*4;
    auto p=cast(SRgba8*)malloc(bytes);enforce(p !is null);watch_payload(p,tag);
    p[0..side*side]=SRgba8(19,2,3,255);
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(p,bytes,resource)){free(p);enforce(false);}
    RasterLease!SRgba8 result;
    enforce(tryImportOwnedRaster!SRgba8(resource,[PlaneByteLayout(0,cast(ptrdiff_t)(side*4),4)],Region2D(0,0,side,side),result).ok);
    return result;
}
private OwnedPayloadPlan plan() @safe {
    OwnedPayloadPlan p;enforce(tryPlanOwnedRgbaPayload(Region2D(0,0,4,4),128,p)==OwnedPayloadStatus.admissible);return p;
}
private void reentrant() @safe {
    GenerationCache cache=GenerationCache(128);
    auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(16);
    enforce(cache.adoptCompleted(0,id,owner));GenerationDelivery d;
    enforce(cache.tryDeliver(0,d)&&cache.evict(0));
    enforce(d.withView((scope RasterView!SRgba8 frame) @safe {
        SRgba8 p;enforce(frame.trySample(0,0,0,p)&&p.r==19);
        enforce(d.close());
        // No post-free frame read: the free event alone disproves full-callback lifetime.
        enforce(frees(16)==1&&ledger.charged==0);
        writeln("COUNTEREXAMPLE reentrant: last handle closed, payload freed and charge refunded INSIDE withView callback");
        return true;
    }));
}
private void metadata() @safe {
    GenerationCache cache=GenerationCache(136);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),8,4,id));auto owner=fresh(17);
    enforce(cache.adoptCompleted(0,id,owner));GenerationDelivery d;enforce(cache.tryDeliver(0,d));
    enforce(ledger.charged==68&&ledger.retainedPayloadBytes==68&&ledger.cachePayloadBytes==68&&ledger.deliveredPayloadBytes==68);
    writeln("COUNTEREXAMPLE naming: actual payload=64; retainedMetadata=4; *PayloadBytes accessors=68");
    enforce(cache.evict(0)&&d.close()&&frees(17)==1);
}
private void foreignAlias() @safe {
    GenerationCache cache=GenerationCache(128);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(18);auto hidden=owner;
    enforce(cache.adoptCompleted(0,id,owner));GenerationDelivery d;enforce(cache.tryDeliver(0,d)&&cache.evict(0));
    enforce(d.close()&&ledger.charged==0&&frees(18)==0);
    scope auto v=hidden.view();SRgba8 p;enforce(v.trySample(0,0,0,p)&&p.r==19);
    writeln("COUNTEREXAMPLE open adoption: charge=0 while hidden public lease retains 64-byte payload");
    hidden=RasterLease!SRgba8.init;enforce(frees(18)==1);
}
private void mismatchedProducer() @safe {
    GenerationCache cache=GenerationCache(128);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(19,8);
    enforce(cache.adoptCompleted(0,id,owner));GenerationDelivery d;enforce(cache.tryDeliver(0,d));
    enforce(ledger.charged==64);
    enforce(d.withView((scope RasterView!SRgba8 frame) @safe {return frame.width==8&&frame.height==8;}));
    writeln("COUNTEREXAMPLE producer-plan mismatch: accepted fresh 256-byte backing under 64-byte retained charge");
    enforce(cache.evict(0)&&d.close()&&frees(19)==1);
}
void main() @safe { reentrant();metadata();foreignAlias();mismatchedProducer(); }
