module app;
import imagery.matching.features;
import imagery.matching.pair;
import imagery.matching.sift;
import raster : RasterView, RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import std.exception : enforce, assertThrown;
import std.algorithm.mutation : move;
import std.math : abs, PI;
import std.stdio : writeln;
import core.stdc.stdlib : malloc, free;
import core.memory : GC;

private MatchLimits limits() @safe { return MatchLimits(8_000_000,8_000_000,20_000_000); }

private LocalFeatures make(double s=1,double tx=0,double ty=0,bool outliers=false,string recipe="external-unit-v1") @safe
{
    LocalKeypoint[16] points;float[16*128] descriptors=0;
    foreach(i;0..16)
    {
        auto x=20+(i%4)*30,y=20+(i/4)*30;
        points[i]=LocalKeypoint(s*x+tx,s*y+ty,1,0,.1);
        if(outliers&&i>=12){points[i].x=150+i;points[i].y=30+i;}
        descriptors[i*128+i]=1;
    }
    LocalFeatures result;
    enforce(points[].tryLocalFeaturesOwned(descriptors[],Region2D(0,0,320,320),recipe,limits(),result).hasValue);
    return result;
}

private void coreContracts() @safe
{
    auto query=make();auto original=make(1,10,12,true);
    // ROI footprint must fit. Query domain is deliberately 320x320, so a
    // translation placing its edge outside the original must abstain.
    PairEvidence evidence;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,limits(),evidence).hasValue);
    enforce(evidence.outcome==PairOutcome.noMatch);
    original=make(1,0,0,true);
    const pairBefore=GC.stats().allocatedInCurrentThread;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,limits(),evidence).hasValue);
    const pairBytes=GC.stats().allocatedInCurrentThread-pairBefore;
    writeln("PAIR_GC_BYTES=",pairBytes,"; work=",evidence.workBytes,
        "; result=",evidence.correspondences.length*LocalCorrespondence.sizeof);
    enforce(evidence.outcome==PairOutcome.matched&&evidence.inlierCount==12&&abs(evidence.scale-1)<1e-12);
    auto strictRatio=PairParameters.init;strictRatio.ratio=1e-200;
    PairEvidence exact;
    enforce(query.tryMatchLocalFeatures(original,strictRatio,limits(),exact).hasValue);
    enforce(exact.outcome==PairOutcome.matched&&exact.inlierCount==12);
    auto retained=evidence.correspondences;
    auto saved=evidence;
    auto small=limits();small.maxComparisons=1;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,small,evidence).hasError);
    enforce(evidence.correspondences is saved.correspondences);
    small=limits();small.maxWorkBytes=0;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,small,evidence).hasError);
    small=limits();small.maxResultBytes=0;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,small,evidence).hasError);
    small=limits();small.cancelled=()=>true;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,small,evidence).hasError);
    enforce(evidence.correspondences is saved.correspondences);
    small.cancelled=(){throw new Exception("test cancellation callback");return false;};
    assertThrown!Exception({cast(void)query.tryMatchLocalFeatures(original,PairParameters.init,small,evidence);}());
    enforce(evidence.correspondences is saved.correspondences);
    auto incompatible=make(1,0,0,false,"other");
    enforce(query.tryMatchLocalFeatures(incompatible,PairParameters.init,limits(),evidence).hasError);
    auto p=PairParameters.init;p.ratio=1;
    enforce(query.tryMatchLocalFeatures(original,p,limits(),evidence).hasError);
    // Uniform duplicate descriptors fail the ratio even though zero distances exist.
    auto points=query.points.dup;auto duplicate=new float[points.length*128];duplicate[]=0;
    foreach(i;0..points.length)duplicate[i*128]=1;
    LocalFeatures repeated;
    enforce(points.tryLocalFeaturesOwned(duplicate,query.domain,"repeat",limits(),repeated).hasValue);
    enforce(repeated.tryMatchLocalFeatures(repeated,PairParameters.init,limits(),evidence).hasValue);
    enforce(evidence.outcome==PairOutcome.insufficientEvidence);
    // Successful empty differs from .init; imports reject malformed numerics/norms.
    LocalFeatures empty;
    enforce(tryLocalFeaturesOwned(null,null,Region2D(0,0,32,32),"external-unit-v1",limits(),empty).hasValue);
    enforce(empty.initialized&&empty.points.length==0);
    enforce(empty.tryMatchLocalFeatures(query,PairParameters.init,limits(),evidence).hasValue);
    enforce(evidence.outcome==PairOutcome.insufficientEvidence);
    duplicate[0]=float.nan;
    enforce(points.tryLocalFeaturesOwned(duplicate,query.domain,"repeat",limits(),empty).hasError);
    enforce(empty.initialized&&empty.points.length==0);
    auto moved=move(query);
    // Phobos may copy trivial GC snapshots on move; no moved-from reset is promised.
    enforce(moved.initialized&&moved.points is query.points);
    query=LocalFeatures.init;original=LocalFeatures.init;evidence=PairEvidence.init;
    enforce(retained.length==16&&retained[0].inlier);
    static assert(!__traits(compiles,{LocalFeatures v; v.points[0].x=1;}));
    static assert(!__traits(compiles,{LocalFeatures v; v.descriptors[0]=0;}));
    static assert(!__traits(compiles,{SiftWorkspace a;auto b=a;}));
    static assert(!__traits(compiles,LocalFeatures(null,null,"forged",Region2D(0,0,32,32))));
    static assert(!__traits(compiles,SiftWorkspace(null,null,null)));
    static assert(!__traits(compiles,{SiftWorkspace w;LocalFeatures v;
        RasterView!double.init.trySiftOwned(Region2D(0,0,32,32),SiftParameters(1024,64),limits(),w,v);}));
}

// Test-only owner construction. Pixel values are identical across signed-stride
// and interleaved-padding layouts; production sees checked RasterViews only.
private RasterLease!T raster(T)(bool interleaved,bool rx,bool ry,size_t width=192,size_t height=160) @trusted
{
    const step=interleaved?3:1,row=width*step+7,count=row*height;
    auto memory=cast(T*)malloc(count*T.sizeof);enforce(memory !is null);memory[0..count]=0;
    const origin=(rx?(width-1)*step:0)+(ry?(height-1)*row:0);
    const dx=rx?-cast(ptrdiff_t)step:cast(ptrdiff_t)step,dy=ry?-cast(ptrdiff_t)row:cast(ptrdiff_t)row;
    foreach(y;0..height)foreach(x;0..width)
    {
        const n=cast(ubyte)((((x/12)*2654435761u^(y/12)*2246822519u)>>17)%192+(x*73+y*131)%32);
        static if(is(T==float))const value=n/255.0f;else const value=n;
        memory[cast(ptrdiff_t)origin+cast(ptrdiff_t)x*dx+cast(ptrdiff_t)y*dy]=value;
    }
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,count*T.sizeof,resource)){free(memory);enforce(false);}
    RasterLease!T result;
    enforce(tryImportOwnedRaster!T(resource,[PlaneByteLayout(origin*T.sizeof,dy*T.sizeof,dx*T.sizeof)],
        Region2D(0,0,width,height),result).ok);
    return result;
}

private void nativeContracts() @safe
{
    auto base=raster!ubyte(false,false,false);
    SiftWorkspace workspace;LocalFeatures reference;
    const roi=Region2D(3,5,180,144),params=SiftParameters(100_000,128);
    enforce(base.view.trySiftOwned(roi,params,limits(),workspace,reference).hasValue);
    enforce(reference.initialized&&reference.points.length>8);
    auto held=reference.points;
    const work=workspace.payloadBytes;
    foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
    {
        auto source=raster!ubyte(interleaved,rx,ry);LocalFeatures features;
        enforce(source.view.trySiftOwned(roi,params,limits(),workspace,features).hasValue);
        enforce(features.points==reference.points&&features.descriptors==reference.descriptors);
    }
    auto floats=raster!float(true,true,true);LocalFeatures same;
    enforce(floats.view.trySiftOwned(roi,params,limits(),workspace,same).hasValue);
    enforce(same.points==reference.points&&same.descriptors==reference.descriptors);
    const warmBefore=GC.stats().allocatedInCurrentThread;
    enforce(base.view.trySiftOwned(roi,params,limits(),workspace,same).hasValue);
    const warmBytes=GC.stats().allocatedInCurrentThread-warmBefore;
    writeln("SIFT_WARM_GC_BYTES=",warmBytes,"; retained_work=",workspace.payloadBytes,
        "; result=",same.payloadBytes);
    // Independent ROI phase: compare a physically cropped owner, translating points back.
    auto crop=raster!ubyte(false,false,false,180,144);
    bool writable;scope auto view=crop.tryWritableView(writable);enforce(writable);
    foreach(y;0..144)foreach(x;0..180)
    {ubyte v;enforce(base.view.trySample(0,x+3,y+5,v)&&view.trySetSample(0,x,y,v));}
    LocalFeatures cropped;
    enforce(crop.view.trySiftOwned(Region2D(0,0,180,144),params,limits(),workspace,cropped).hasValue);
    enforce(cropped.points.length==reference.points.length&&cropped.descriptors==reference.descriptors);
    foreach(i,p;cropped.points)
    {enforce(p.x+3==reference.points[i].x&&p.y+5==reference.points[i].y);}
    // Independent integer 90-degree rotation: check source-coordinate and
    // clockwise-radian orientation covariance, plus normalized descriptors.
    auto rotated=raster!ubyte(false,false,false,144,180);
    scope auto rw=rotated.tryWritableView(writable);enforce(writable);
    foreach(y;0..144)foreach(x;0..180)
    {ubyte v;enforce(crop.view.trySample(0,x,y,v)&&rw.trySetSample(0,143-y,x,v));}
    LocalFeatures turned;
    enforce(rotated.view.trySiftOwned(Region2D(0,0,144,180),params,limits(),workspace,turned).hasValue);
    size_t covariant=0;
    foreach(i,p;cropped.points)
    {
        foreach(j,r;turned.points)
        {
            if(abs(r.x-(143-p.y))>1.5||abs(r.y-p.x)>1.5)continue;
            const angle=abs(p.orientation+PI/2-r.orientation);
            const wrapped=angle>PI?abs(angle-2*PI):angle;
            if(wrapped>.2)continue;
            double distance=0;
            foreach(k;0..128)
            {const d=cast(double)cropped.descriptors[i*128+k]-turned.descriptors[j*128+k];distance+=d*d;}
            if(distance<.15){++covariant;break;}
        }
    }
    enforce(covariant>=8,"SIFT orientation/descriptor rotation control");
    auto bad=limits();bad.maxWorkBytes=work-1;
    enforce(base.view.trySiftOwned(roi,params,bad,workspace,same).hasError);
    bad=limits();bad.maxResultBytes=0;
    enforce(base.view.trySiftOwned(roi,params,bad,workspace,same).hasError);
    bad=limits();bad.cancelled=()=>true;
    enforce(base.view.trySiftOwned(roi,params,bad,workspace,same).hasError);
    enforce(same.points is reference.points || same.points==reference.points);
    // Invalid float and validity support do not publish partial descriptors.
    scope auto fw=floats.tryWritableView(writable);enforce(writable);
    foreach(value;[-.1f,1.1f,float.infinity,float.nan])
    {
        enforce(fw.trySetSample(0,10,10,value));
        enforce(floats.view.trySiftOwned(roi,params,limits(),workspace,same).hasError);
    }
    auto mask=raster!ubyte(false,false,false);
    scope auto mw=mask.tryWritableView(writable);enforce(writable);
    foreach(y;0..mask.view.height)foreach(x;0..mask.view.width)enforce(mw.trySetSample(0,x,y,255));
    enforce(mw.trySetSample(0,0,0,0)); // Outside the independent ROI does not affect support.
    enforce(base.view.trySiftOwned(roi,params,limits(),workspace,same,mask.view).hasValue);
    enforce(same.points==reference.points&&same.descriptors==reference.descriptors);
    enforce(mw.trySetSample(0,10,10,0));
    enforce(base.view.trySiftOwned(roi,params,limits(),workspace,same,mask.view).hasError);
    base=RasterLease!ubyte.init;
    enforce(held.length>8&&same.points==reference.points&&workspace.payloadBytes==work);
}

int main() @safe
{
    coreContracts();
    version(TestNativeSift)nativeContracts();
    else
    {
        auto source=raster!ubyte(false,false,false);SiftWorkspace w;LocalFeatures f;
        enforce(source.view.trySiftOwned(Region2D(0,0,32,32),SiftParameters(1024,64),limits(),w,f).hasError);
    }
    writeln("LOCAL_MATCHING_CONTRACTS=PASS");return 0;
}
