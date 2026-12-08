module targeted;
import owned_generation_delivery;
import owned_payload_budget;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import color : SRgba8;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import core.memory : GC;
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
        GC.collect();
        enforce(frees(16)==0&&ledger.charged==64&&ledger.borrowedPayloadBytes==64&&ledger.deliveredPayloadBytes==0);
        enforce(frame.trySample(0,0,0,p)&&p.r==19);
        return true;
    }));
    enforce(frees(16)==1&&ledger.charged==0&&ledger.borrowedPayloadBytes==0);
    writeln("PASS fixed reentrant close + GC + read; refund after callback");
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
private void nestedException() @safe {
    GenerationCache cache=GenerationCache(128);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(20);enforce(cache.adoptCompleted(0,id,owner));
    GenerationDelivery d;enforce(cache.tryDeliver(0,d)&&cache.evict(0));
    bool caught;
    try {
        d.withView((scope RasterView!SRgba8 outer) @safe {
            enforce(d.withView((scope RasterView!SRgba8 inner) @safe {
                enforce(d.close());GC.collect();SRgba8 p;
                enforce(frees(20)==0&&ledger.borrowedPayloadBytes==64&&ledger.charged==64);
                return inner.trySample(0,0,0,p)&&p.r==19;
            }));
            SRgba8 p;enforce(outer.trySample(0,0,0,p)&&p.r==19);
            enforce(frees(20)==0&&ledger.charged==64);
            if(outer.width)throw new Exception("expected nested borrow unwinding");
            return false;
        });
    } catch(Exception e) { enforce(e.msg=="expected nested borrow unwinding");caught=true; }
    enforce(caught&&frees(20)==1&&ledger.charged==0&&ledger.borrowedPayloadBytes==0);
    writeln("PASS nested borrowers + close + inner return + outer Exception + refund exactly once");
}
private void slotDuringBorrow() @safe {
    GenerationCache cache=GenerationCache(256);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(21);enforce(cache.adoptCompleted(0,id,owner));
    GenerationDelivery d;enforce(cache.tryDeliver(0,d)&&cache.evict(0));
    enforce(!d.withView((scope RasterView!SRgba8 oldFrame) @safe {
        enforce(d.close());size_t newer;
        enforce(cache.tryReserve(0,plan(),0,0,newer)&&newer!=id);
        auto b=fresh(22);enforce(cache.adoptCompleted(0,newer,b)&&cache.tryDeliver(0,d)&&cache.evict(0));
        enforce(ledger.charged==128&&ledger.borrowedPayloadBytes==64&&ledger.deliveredPayloadBytes==64);
        SRgba8 p;enforce(oldFrame.trySample(0,0,0,p)&&p.r==19);
        enforce(frees(21)==0&&frees(22)==0);return false;
    }));
    enforce(frees(21)==1&&frees(22)==0&&ledger.charged==64);
    enforce(d.close()&&frees(22)==1&&ledger.charged==0);
    writeln("PASS old record pinned across same-slot/new-handle replacement and false callback result");
}
private void automaticDestruction() @safe {
    {
        GenerationDelivery survivor;
        {
            GenerationCache cache=GenerationCache(128);size_t id;
            enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(23);
            enforce(cache.adoptCompleted(0,id,owner)&&cache.tryDeliver(0,survivor));
            // Deliberately keep cache entry populated: cache destructor must evict.
        }
        GC.collect();enforce(frees(23)==0);
        enforce(survivor.withView((scope RasterView!SRgba8 v) @safe {
            SRgba8 p;return v.trySample(0,0,0,p)&&p.r==19;
        }));
        // No explicit survivor.close: automatic final-delivery destructor required.
    }
    enforce(frees(23)==1);
    {
        GenerationCache cache=GenerationCache(128);size_t id;
        enforce(cache.tryReserve(0,plan(),0,0,id));auto owner=fresh(24);
        enforce(cache.adoptCompleted(0,id,owner));
    }
    enforce(frees(24)==1);
    writeln("PASS populated cache destructor, surviving handle without audit root, automatic final close");
}
void main() @safe { reentrant();nestedException();slotDuringBorrow();automaticDestruction();metadata();foreignAlias();mismatchedProducer(); }
