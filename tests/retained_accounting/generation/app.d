module generation_probe;
import owned_generation_delivery;
import owned_payload_budget;
import color : SRgba8;
import raster : RasterLease,RasterView,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import core.stdc.stdlib : malloc,free;
import core.memory : GC;
import core.time : MonoTime;
import std.algorithm.mutation : move;
import std.exception : enforce;
import std.stdio : writeln;
extern(C) void watch_payload(void*,size_t) nothrow @nogc;
extern(C) size_t payload_frees(size_t) nothrow @nogc;
// Test-only serial FFI observation; guard the witness array before reading it.
private size_t frees(size_t tag) @trusted nothrow @nogc
{if(tag>=32)return size_t.max;return payload_frees(tag);}
private RasterLease!SRgba8 fresh(size_t tag,ubyte value) @trusted
{
    // Research fixture only: fresh initialized 64-byte malloc payload is adopted
    // via public raster-d import; no foreign aliases or custom release callback.
    auto pixels=cast(SRgba8*)malloc(64);enforce(pixels !is null);watch_payload(pixels,tag);pixels[0..16]=SRgba8(value,2,3,255);
    OwnedByteResource resource;if(!tryAdoptMallocResource(pixels,64,resource)){free(pixels);enforce(false);}
    RasterLease!SRgba8 owner;enforce(tryImportOwnedRaster!SRgba8(resource,[PlaneByteLayout(0,16,4)],Region2D(0,0,4,4),owner).ok);return owner;
}
private OwnedPayloadPlan plan() @safe
{OwnedPayloadPlan p;enforce(tryPlanOwnedRgbaPayload(Region2D(0,0,4,4),128,p)==OwnedPayloadStatus.admissible);return p;}
private bool put(ref GenerationCache cache,size_t slot,size_t tag,ubyte value,out size_t id) @safe
{
    if(!cache.tryReserve(slot,plan(),0,0,id))return false;
    RasterLease!SRgba8 owner;
    scope(failure){owner=RasterLease!SRgba8.init;cache.abort(slot,id);}
    owner=fresh(tag,value);enforce(cache.adoptCompleted(slot,id,owner));enforce(owner.view.planeCount==0);return true;
}
private void check(ref GenerationDelivery d,ubyte value) @safe
{
    enforce(d.withView((scope RasterView!SRgba8 frame) @safe {
        if(frame.width!=4||frame.height!=4||frame.planeCount!=1)return false;
        foreach(y;0..4)foreach(x;0..4){SRgba8 p;if(!frame.trySample(0,x,y,p)||p!=SRgba8(value,2,3,255))return false;}
        return true;
    }));
}
private void lifecycle() @safe
{
    GenerationDelivery a,a2,b,c;
    {
        auto cache=GenerationCache(320);auto ledger=cache.auditForResearch();size_t aid,bid,cid;
        enforce(put(cache,0,8,10,aid)&&cache.tryDeliver(0,a)&&cache.tryDeliver(0,a2));
        enforce(ledger.charged==64&&ledger.subscribers(aid)==2&&frees(8)==0);
        enforce(ledger.cacheChargeBytes==64&&ledger.deliveredChargeBytes==64&&ledger.retainedChargeBytes==64&&ledger.reservedChargeBytes==0);
        enforce(cache.evict(0));enforce(ledger.cacheChargeBytes==0&&ledger.deliveredChargeBytes==64&&ledger.retainedChargeBytes==64);check(a,10);check(a2,10);
        enforce(put(cache,0,9,20,bid)&&bid!=aid&&cache.tryDeliver(0,b)&&cache.evict(0));
        enforce(put(cache,0,10,30,cid)&&cid!=bid&&cid!=aid&&cache.tryDeliver(0,c)&&cache.evict(0));
        enforce(ledger.charged==192&&ledger.active==3&&ledger.cacheChargeBytes==0&&ledger.deliveredChargeBytes==192&&ledger.retainedChargeBytes==192);size_t denied;
        enforce(!cache.tryReserve(0,plan(),0,0,denied)); // bounded metadata, even though byte reservation would fit
        enforce(!cache.evict(0)&&!cache.abort(0,aid)); // stale generation cannot alter old/new charges
        enforce(a.close()&&!a.close());enforce(ledger.charged==192&&frees(8)==0);
        auto moved=move(a2);enforce(!a2.live);check(moved,10);enforce(moved.tryRetain(a2));
        enforce(moved.close()&&frees(8)==0);check(a2,10);
        ledger=null; // no audit reference keeps metadata alive after cache destruction
    }
    GC.collect();check(a2,10);check(b,20);check(c,30);
    enforce(frees(8)==0&&frees(9)==0&&frees(10)==0);
    enforce(a2.close()&&frees(8)==1);enforce(c.close()&&frees(10)==1);check(b,20);
    enforce(b.close()&&frees(9)==1);
}
private void budgetCancel() @safe
{
    auto tooSmall=GenerationCache(127);size_t id;enforce(!tooSmall.tryReserve(0,plan(),0,0,id));enforce(tooSmall.auditForResearch.charged==0);
    auto exact=GenerationCache(128);enforce(exact.tryReserve(0,plan(),0,0,id));enforce(exact.auditForResearch.charged==128&&exact.auditForResearch.reservedChargeBytes==128&&exact.auditForResearch.retainedChargeBytes==0);
    // Pre-production cancellation refunds only a pending reservation.
    enforce(exact.abort(0,id)&&!exact.abort(0,id)&&exact.auditForResearch.charged==0);
    // Imported but unpublished cancellation drops the real owner before refund.
    enforce(exact.tryReserve(0,plan(),0,0,id));auto temporary=fresh(11,40);temporary=RasterLease!SRgba8.init;
    enforce(frees(11)==1&&exact.abort(0,id)&&exact.auditForResearch.charged==0);
    enforce(put(exact,0,12,50,id));GenerationDelivery one,two;enforce(exact.tryDeliver(0,one)&&exact.tryDeliver(0,two));
    // Subscriber unsubscribe/late cancel affects only its own delivered handle.
    enforce(one.close()&&exact.auditForResearch.charged==64);check(two,50);enforce(exact.evict(0));check(two,50);
    enforce(two.close()&&frees(12)==1&&exact.auditForResearch.charged==0);
}
private void reentrantBorrow() @safe
{
    auto cache=GenerationCache(128);auto ledger=cache.auditForResearch();size_t id;
    enforce(put(cache,0,15,70,id));GenerationDelivery only;enforce(cache.tryDeliver(0,only)&&cache.evict(0));
    enforce(only.withView((scope RasterView!SRgba8 frame) @safe {
        enforce(only.close());GC.collect();
        enforce(ledger.deliveredChargeBytes==0&&ledger.borrowedChargeBytes==64&&ledger.retainedChargeBytes==64&&frees(15)==0);
        SRgba8 value;return frame.trySample(0,0,0,value)&&value==SRgba8(70,2,3,255);
    }));
    enforce(ledger.charged==0&&frees(15)==1);
    enforce(put(cache,0,16,80,id));GenerationDelivery second;enforce(cache.tryDeliver(0,second)&&cache.evict(0));bool caught=false;
    try{second.withView((scope RasterView!SRgba8 frame) @safe {enforce(second.close()&&frees(16)==0);if(frame.width)throw new Exception("borrow");return false;});}
    catch(Exception e){caught=e.msg=="borrow";}
    enforce(caught&&ledger.charged==0&&frees(16)==1);
}
private void surchargeIsNotPixels() @safe
{
    auto cache=GenerationCache(160);auto ledger=cache.auditForResearch();size_t id;
    enforce(cache.tryReserve(0,plan(),32,16,id)&&ledger.reservedChargeBytes==160);
    auto owner=fresh(17,90);enforce(cache.adoptCompleted(0,id,owner));GenerationDelivery a,b;
    enforce(cache.tryDeliver(0,a)&&cache.tryDeliver(0,b));
    // 80 is a declared charge (64 requested pixel bytes + 16 bookkeeping), not an
    // observation of allocator bytes or RSS. Overlapping charges are not added.
    enforce(ledger.cacheChargeBytes==80&&ledger.deliveredChargeBytes==80&&ledger.retainedChargeBytes==80&&frees(17)==0);
    enforce(cache.evict(0)&&a.close()&&ledger.retainedChargeBytes==80&&frees(17)==0);
    enforce(b.close()&&ledger.charged==0&&frees(17)==1);
}
private void costs() @safe
{
    const before=GC.stats.allocatedInCurrentThread;auto cache=GenerationCache(128);const metadata=GC.stats.allocatedInCurrentThread-before;size_t id;
    enforce(put(cache,0,13,60,id));GenerationDelivery source;enforce(cache.tryDeliver(0,source));auto raw=fresh(14,60);
    enum rounds=20000;size_t checksum=0;const allocations=GC.stats.allocatedInCurrentThread;
    foreach(mode;0..3)
    {
        double[5] times;
        foreach(round;0..8)
        {
            const start=MonoTime.currTime;
            foreach(i;0..rounds)
            {
                SRgba8 sample;
                if(mode==0){auto copy=raw;scope auto view=copy.view;enforce(view.trySample(0,i%4,(i/4)%4,sample));}
                else
                {
                    GenerationDelivery hit;enforce(mode==1?cache.tryDeliver(0,hit):source.tryRetain(hit));
                    enforce(hit.trySample(i%4,(i/4)%4,sample));enforce(hit.close());
                }
                checksum+=sample.r;
            }
            const elapsed=(MonoTime.currTime-start).total!"nsecs"/cast(double)rounds;
            if(round>=3)times[round-3]=elapsed;
        }
        import std.algorithm : sort;times[].sort;
        writeln("ACCOUNTING_COST mode=",mode," median_ns=",times[2]," rounds_ns=",times);
    }
    enforce(checksum==3*8*rounds*60);
    // Formatting allocates; measure the acquisition loops separately below.
    const beforeLoops=GC.stats.allocatedInCurrentThread;
    foreach(i;0..rounds){GenerationDelivery hit;enforce(cache.tryDeliver(0,hit));enforce(hit.close());}
    const delta=GC.stats.allocatedInCurrentThread-beforeLoops;enforce(delta==0);
    raw=RasterLease!SRgba8.init;enforce(frees(14)==1&&cache.evict(0)&&source.close()&&frees(13)==1);
    writeln("ACCOUNTING_STORAGE metadata_gc_bytes=",metadata," delivery_size=",GenerationDelivery.sizeof," cache_size=",GenerationCache.sizeof," acquisition_loop_gc_bytes=",delta);
}
void main() @safe
{lifecycle();budgetCancel();reentrantBorrow();surchargeIsNotPixels();costs();writeln("GENERATION_PROOF=PASS; real SRgba8, cache-object exit, same-slot A/B/C, complete frame borrows, ten tagged frees, pending/late cancellation and separate payload/metadata costs");}
