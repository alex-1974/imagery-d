module app;

import imagery.matching.features;
import imagery.matching.sift;
import imagery.matching.pair;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import std.algorithm : sort, min, max;
import std.array : array;
import std.conv : to;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.exception : enforce;
import std.file : read, readText, write;
import std.json;
import std.math : sqrt, abs;
import std.path : dirName, buildPath;
import std.stdio : writeln, stderr;
import std.parallelism : TaskPool;
import core.stdc.stdlib : malloc, free;
import core.memory : GC;
import core.atomic : atomicOp;

// Consumer explicitly selects serial OpenCV before starting its own query pool.
extern(C) void cvSetNumThreads(int);

private RasterLease!ubyte pixels(JSONValue item,string base) @trusted
{
    const w=to!size_t(item["width"].integer),h=to!size_t(item["height"].integer);
    const data=read(buildPath(base,item["path"].str));
    enforce(data.length==w*h,"gray file size");
    auto memory=malloc(data.length);enforce(memory !is null);
    (cast(ubyte*)memory)[0..data.length]=cast(const(ubyte)[])data;
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,data.length,resource)){free(memory);enforce(false);}
    RasterLease!ubyte result;
    enforce(tryImportOwnedRaster!ubyte(resource,[PlaneByteLayout(0,cast(ptrdiff_t)w,1)],Region2D(0,0,w,h),result).ok);
    return result;
}

private LocalFeatures extract(JSONValue item,string base,ref SiftWorkspace workspace,
    out double seconds,out ulong gcBytes)
{
    auto image=pixels(item,base);
    LocalFeatures result;
    auto clock=StopWatch(AutoStart.yes);
    const allocatedBefore=GC.stats().allocatedInCurrentThread;
    enforce(image.view().trySiftOwned(Region2D(0,0,image.view.width,image.view.height),
        SiftParameters(1024*1024,512),MatchLimits(1_000_000,4_000_000),workspace,result).hasValue,
        "public SIFT extraction failed: "~item["id"].str);
    gcBytes=GC.stats().allocatedInCurrentThread-allocatedBefore;
    seconds=clock.peek.total!"nsecs"/1e9;
    return result; // pixel owner is destroyed here; descriptors remain independent.
}

private PairEvidence verify(LocalFeatures query,LocalFeatures original)
{
    PairEvidence result;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,
        MatchLimits(1_000_000,4_000_000,512UL*512),result).hasValue,"pair verification failed");
    return result;
}

private JSONValue evaluate(JSONValue item,string base,LocalFeatures[] originals,
    string[] families,string[] ids,ref SiftWorkspace workspace)
{
    double extractionSeconds;ulong extractionGC;
    auto query=extract(item,base,workspace,extractionSeconds,extractionGC);
    auto clock=StopWatch(AutoStart.yes);
    struct Candidate {size_t index;PairEvidence evidence;}
    Candidate[] accepted;
    ulong comparisons;size_t maxWork;
    const allocatedBefore=GC.stats().allocatedInCurrentThread;
    foreach(i,ref original;originals)
    {
        auto evidence=verify(query,original);
        comparisons+=evidence.comparisons;maxWork=max(maxWork,evidence.workBytes);
        if(evidence.outcome==PairOutcome.matched)accepted~=Candidate(i,evidence);
    }
    sort!((a,b)=>a.evidence.inlierCount>b.evidence.inlierCount||
        (a.evidence.inlierCount==b.evidence.inlierCount&&a.index<b.index))(accepted);
    const pairSeconds=clock.peek.total!"nsecs"/1e9;
    const pairGC=GC.stats().allocatedInCurrentThread-allocatedBefore;
    JSONValue[] candidates;
    size_t trueRank=size_t.max,falseAccepts;
    foreach(rank,c;accepted)
    {
        const isTrue=item["family"].type==JSONType.string&&families[c.index]==item["family"].str;
        if(isTrue&&trueRank==size_t.max)trueRank=rank;
        if(!isTrue)++falseAccepts;
        JSONValue candidate;
        candidate["original"]=ids[c.index];candidate["inliers"]=c.evidence.inlierCount;
        candidate["rms"]=c.evidence.rms;candidate["scale"]=c.evidence.scale;
        candidate["tx"]=c.evidence.translationX;candidate["ty"]=c.evidence.translationY;
        candidate["span_x"]=c.evidence.querySpanX;candidate["span_y"]=c.evidence.querySpanY;
        JSONValue[] corners;
        foreach(p;c.evidence.footprint)corners~=JSONValue([JSONValue(p.x),JSONValue(p.y)]);
        candidate["footprint"]=corners;
        if(isTrue&&"transform" in item.object)
        {
            const t=item["transform"].array;
            double number(JSONValue v){return v.type==JSONType.integer?cast(double)v.integer:v.floating;}
            const sx=number(t[0]),sy=number(t[1]),tx=number(t[2]),ty=number(t[3]);
            const w=cast(double)item["width"].integer,h=cast(double)item["height"].integer;
            MatchPoint[4] expected=[MatchPoint(-.5,-.5),MatchPoint(w-.5,-.5),MatchPoint(w-.5,h-.5),MatchPoint(-.5,h-.5)];
            double worst=0;
            foreach(k,p;expected)
            {
                const dx=c.evidence.footprint[k].x-(sx*p.x+tx),dy=c.evidence.footprint[k].y-(sy*p.y+ty);
                worst=max(worst,sqrt(dx*dx+dy*dy));
            }
            const l=-.5*sx+tx,r=(w-.5)*sx+tx,top=-.5*sy+ty,b=(h-.5)*sy+ty;
            const a=c.evidence.footprint[0],z=c.evidence.footprint[2];
            const intersection=max(0.0,min(r,z.x)-max(l,a.x))*max(0.0,min(b,z.y)-max(top,a.y));
            candidate["corner_error"]=worst;
            candidate["iou"]=intersection/((r-l)*(b-top)+(z.x-a.x)*(z.y-a.y)-intersection);
        }
        candidates~=candidate;
    }
    JSONValue result;
    result["id"]=item["id"];result["family"]=item["family"];
    if("split" in item.object)result["split"]=item["split"];
    if("scale" in item.object)result["scale"]=item["scale"];
    if("area" in item.object)result["area"]=item["area"];
    result["true_rank"]=trueRank==size_t.max?-1:cast(long)trueRank;
    result["false_accepts"]=falseAccepts;result["candidates"]=candidates;
    result["ambiguous"]=accepted.length>1;
    result["extraction_seconds"]=extractionSeconds;result["pair_seconds"]=pairSeconds;
    result["extraction_gc_bytes"]=extractionGC;result["pair_scan_gc_bytes"]=pairGC;
    result["query_seconds"]=pairSeconds+extractionSeconds;
    result["query_features"]=query.points.length;result["query_payload_bytes"]=query.payloadBytes;
    result["extract_work_bytes"]=workspace.payloadBytes;result["pair_work_bytes"]=maxWork;
    result["comparisons"]=comparisons;
    return result;
}

int main(string[] args)
{
    enforce(args.length>=4,"usage: consumer manifest.json calibration|holdout output.json [threads]");
    cvSetNumThreads(1);
    auto manifest=parseJSON(readText(args[1]));
    const base=dirName(args[1]),split=args[2];
    enforce(split=="calibration"||split=="holdout");
    const threads=args.length>4?to!size_t(args[4]):1;
    enforce(threads>=1&&threads<=32);
    auto wall=StopWatch(AutoStart.yes);
    LocalFeatures[] originals;string[] families,ids;
    SiftWorkspace workspace;
    double originalSeconds=0;size_t cacheBytes=0;
    foreach(item;manifest["originals"].array)
    {
        // Calibration never accesses held-out pixels. Holdout scans the complete catalog.
        if(split=="calibration"&&item["split"].str!=split)continue;
        double seconds;ulong gcBytes;
        auto feature=extract(item,base,workspace,seconds,gcBytes);
        cacheBytes+=feature.payloadBytes;originalSeconds+=seconds;
        originals~=feature;families~=item["family"].str;ids~=item["id"].str;
    }
    enforce(originals.length>1);
    JSONValue[] queries;
    foreach(item;manifest["queries"].array)if(item["split"].str==split)queries~=item;
    queries~=manifest["controls"].array;
    auto results=new JSONValue[queries.length];
    shared size_t completed;
    void progress()
    {
        const done=atomicOp!"+="(completed,1);
        if(done%64==0||done==queries.length)
            stderr.writeln("verified ",done,"/",queries.length," queries");
    }
    if(threads==1)
    {
        foreach(i,item;queries)
        {results[i]=evaluate(item,base,originals,families,ids,workspace);progress();}
    }
    else
    {
        auto pool=new TaskPool(threads);scope(exit)pool.finish();
        // Each task owns its scratch. Immutable descriptors are shared read-only.
        foreach(i,item;pool.parallel(queries,1))
        {SiftWorkspace local;results[i]=evaluate(item,base,originals,families,ids,local);progress();}
    }
    // Identical catalog records must survive pair verification as two candidates.
    string[] duplicateIds;
    foreach(id;["duplicate-a","duplicate-b"])
    {
        auto evidence=verify(originals[0],originals[0]);
        if(evidence.outcome==PairOutcome.matched)duplicateIds~=id;
    }
    enforce(duplicateIds.length==2,"duplicate-original control");
    JSONValue receipt;
    receipt["schema"]=1;receipt["split"]=split;receipt["kind"]=manifest["kind"];
    receipt["recipe"]=originals[0].recipe;receipt["originals"]=originals.length;
    receipt["cache_bytes"]=cacheBytes;receipt["original_extraction_seconds"]=originalSeconds;
    receipt["threads"]=threads;receipt["wall_seconds"]=wall.peek.total!"nsecs"/1e9;
    receipt["duplicate_ids_verified"]=duplicateIds.length;
    receipt["duplicate_outcome"]="ambiguous";receipt["duplicate_ids"]=duplicateIds;
    receipt["queries"]=results;
    write(args[3],receipt.toPrettyString~"\n");
    writeln("wrote ",args[3],"; ",results.length," queries, ",originals.length," cached originals");
    return 0;
}
