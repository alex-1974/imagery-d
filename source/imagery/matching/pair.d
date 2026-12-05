/++
Verify a local-feature pair and locate a query crop in an original. Call
`tryMatchLocalFeatures` on reusable `LocalFeatures`; inspect `PairEvidence`
instead of interpreting descriptor distance as a probability. The model is
positive uniform scale plus translation, mapping query to original pixels.
+/
module imagery.matching.pair;

import imagery.matching.features;
import imagery.matching.features : MatchStatus, stopped;
import std.math : isFinite, abs, sqrt;
import std.algorithm : min, max;

@safe:

/// A successful observation, distinct from request errors. Catalog ambiguity is consumer-owned.
enum PairOutcome : ubyte
{
    /// Too few distinct correspondences to establish the required evidence.
    insufficientEvidence,
    /// Correspondences exist but no admissible, sufficiently spread geometry was found.
    noMatch,
    /// A bounded robust fit satisfies the explicit policy; not proof of provenance.
    matched
}

/// Deterministic matching policy. Defaults are the frozen first copy-matching recipe.
struct PairParameters
{
    /// Strict L2 first/second ratio; squared internally, finite (0,1).
    double ratio = .75;
    /// Maximum residual in original pixels, finite, positive and at most 1e6.
    double residualThreshold = 3;
    /// Smallest admitted positive query-to-original scale.
    double minimumScale = .2;
    /// Largest admitted query-to-original scale, at most 1e6.
    double maximumScale = 5;
    /// At least this many distinct source/query support locations, minimum three.
    uint minimumInliers = 8;
    /// Minimum inlier span along each query axis, as a fraction of ROI size.
    double minimumAxisSpan = .15;
    /// Minimum inlier bounding-box area as a fraction of query ROI area.
    double minimumArea = .05;
    /// Two-point robust hypotheses, 1..65536; repeated samples are permitted.
    uint trials = 256;
    /// Seed of the fixed 32-bit LCG; no process/global random state.
    uint seed = 257;
}

/// Correspondence with geometric evidence; multiple orientations at one location are deduplicated.
struct LocalCorrespondence
{
    /// Query keypoint row.
    size_t queryIndex;
    /// Original keypoint row.
    size_t originalIndex;
    /// Squared L2 descriptor distance, using unit descriptors.
    double squaredDistance;
    /// Original-pixel residual under the final fit; NaN when no model was published.
    double residual;
    /// Whether this correspondence supports the published model.
    bool inlier;
}

/// Pixel-space location; no CRS or axis-order inference.
struct MatchPoint
{
    /// Horizontal original coordinate.
    double x;
    /// Vertical original coordinate.
    double y;
}

/// Immutable correspondences and measured fit evidence, published atomically.
struct PairEvidence
{
    /// Normal recognition outcome; other fields require `matched` before geometric use.
    PairOutcome outcome;
    /// Read-only accepted ratio/mutual correspondences, including geometric outliers.
    immutable(LocalCorrespondence)[] correspondences;
    /// Positive query-to-original uniform scale, only valid for matched.
    double scale;
    /// Horizontal query-to-original translation in original pixels.
    double translationX;
    /// Vertical query-to-original translation in original pixels.
    double translationY;
    /// Transformed query footprint corners: top-left, top-right, bottom-right, bottom-left.
    MatchPoint[4] footprint;
    /// Number of distinct geometric inliers.
    size_t inlierCount;
    /// RMS residual over final inliers, in original pixels.
    double rms;
    /// Inlier x span divided by query ROI width.
    double querySpanX;
    /// Inlier y span divided by query ROI height.
    double querySpanY;
    /// Exact number of descriptor-pair distances evaluated.
    ulong comparisons;
    /// Explicit live D scratch admission, excluding result and allocator overhead.
    size_t workBytes;
}

private struct Model { double s, tx, ty; }
private bool valid(PairParameters p)
{
    return isFinite(p.ratio)&&p.ratio>0&&p.ratio<1&&
        isFinite(p.residualThreshold)&&p.residualThreshold>0&&p.residualThreshold<=1e6&&
        isFinite(p.minimumScale)&&p.minimumScale>0&&isFinite(p.maximumScale)&&
        p.maximumScale>=p.minimumScale&&p.maximumScale<=1e6&&
        p.minimumInliers>=3&&p.minimumInliers<=1_000_000&&
        isFinite(p.minimumAxisSpan)&&p.minimumAxisSpan>=0&&p.minimumAxisSpan<=1&&
        isFinite(p.minimumArea)&&p.minimumArea>=0&&p.minimumArea<=1&&
        p.trials>=1&&p.trials<=65536;
}
private uint next(ref uint state) pure nothrow @nogc
{ state=state*1664525u+1013904223u; return state; }
private double error2(Model model, LocalKeypoint q, LocalKeypoint o) pure nothrow @nogc
{
    const dx=model.s*q.x+model.tx-o.x,dy=model.s*q.y+model.ty-o.y;
    return dx*dx+dy*dy;
}
private bool allowed(Model model, PairParameters p) pure nothrow @nogc
{ return isFinite(model.s)&&isFinite(model.tx)&&isFinite(model.ty)&&
    model.s>=p.minimumScale&&model.s<=p.maximumScale; }

/++
Perform bounded exact matching, mutual nearest checks and seeded robust crop
localization. All descriptor pairs are visited once, O(Q*O*128), with O(Q+O)
working storage plus O(min(Q,O)) evidence. Robust fitting costs O(trials*matches);
exact-location deduplication costs O(matches²). Equal nearest distances fail the
strict ratio; reverse ties retain the smaller query index. Only identical recipe
strings are compatible. No ANN or whole-image hash can remove a candidate here.

The geometric model is q→original positive uniform scale+translation. Inliers
must be distinct, spread over the query and have a footprint contained within
the original ROI up to residualThreshold. Unsupported rotation/perspective may
abstain. Multiple matching catalog originals must be reported by the consumer.
D allocation Errors and cancellation-callback exceptions propagate. All ordinary
errors/cancellation leave output unchanged; successful abstention replaces it.

Params:
 query = Initialized immutable query descriptors and their independent ROI.
 original = Initialized immutable original descriptors with the identical recipe.
 parameters = Ratio, geometric limits, robust sampling and spread policy.
 limits = Explicit pair-comparison, live scratch and result caps, plus cancellation.
 output = Atomically published correspondences, outcome and measured geometry.
Returns: Success (including insufficientEvidence/noMatch), or a request/recipe/budget/cancel error.
+/
MatchStatus tryMatchLocalFeatures(scope LocalFeatures query, scope LocalFeatures original,
    PairParameters parameters, scope MatchLimits limits, ref PairEvidence output)
{
    if (!query.initialized || !original.initialized || !valid(parameters))
        return MatchStatus.failure(MatchError.invalidRequest);
    if (query.recipe!=original.recipe) return MatchStatus.failure(MatchError.incompatibleRecipe);
    const q=query.points,o=original.points;
    const qn=q.length,on=o.length,cap=min(qn,on);
    const comparisons=cast(ulong)qn*on;
    // Feature imports cap rows at one million, making these sums representable on 64-bit.
    if (qn>size_t.max/256 || on>size_t.max/256)
        return MatchStatus.failure(MatchError.budgetExceeded);
    const work=(qn+on)*size_t.sizeof+(2*qn+on)*double.sizeof+cap*LocalCorrespondence.sizeof;
    const result=cap*LocalCorrespondence.sizeof;
    if (comparisons>limits.maxComparisons||work>limits.maxWorkBytes||result>limits.maxResultBytes)
        return MatchStatus.failure(MatchError.budgetExceeded);
    if (stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
    PairEvidence staged;
    staged.workBytes=work;
    if (qn<2||on<2)
    {
        if (stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
        output=staged; return MatchStatus.success();
    }
    auto nearest=new size_t[qn], reverse=new size_t[on];
    auto first=new double[qn],second=new double[qn],back=new double[on];
    nearest[]=size_t.max;reverse[]=size_t.max;
    first[]=double.infinity;second[]=double.infinity;back[]=double.infinity;
    const qd=query.descriptors,od=original.descriptors;
    foreach(i;0..qn)
    {
        if (stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
        const qa=qd[i*128..(i+1)*128];
        foreach(j;0..on)
        {
            const ob=od[j*128..(j+1)*128];
            // Four independent accumulators remove the scalar dependency chain;
            // bounded row slices hoist descriptor-shape checks out of the bin loop.
            double a=0,b=0,c=0,d=0;
            foreach(k;0..32)
            {
                const d0=cast(double)qa[4*k]-ob[4*k],d1=cast(double)qa[4*k+1]-ob[4*k+1];
                const d2=cast(double)qa[4*k+2]-ob[4*k+2],d3=cast(double)qa[4*k+3]-ob[4*k+3];
                a+=d0*d0;b+=d1*d1;c+=d2*d2;d+=d3*d3;
            }
            const distance=(a+b)+(c+d);
            if(distance<first[i]) { second[i]=first[i];first[i]=distance;nearest[i]=j; }
            else if(distance<second[i]) second[i]=distance;
            if(distance<back[j]) { back[j]=distance;reverse[j]=i; }
        }
    }
    staged.comparisons=comparisons;
    auto buffer=new LocalCorrespondence[cap];size_t used=0;
    foreach(i;0..qn)
    {
        const j=nearest[i];
        // A positive but tiny ratio can square to zero. An exact first match
        // with a positive second distance still has ratio zero and must pass.
        if(j==size_t.max||reverse[j]!=i||second[i]<=0||
            !(first[i]==0||first[i]<parameters.ratio*parameters.ratio*second[i]))continue;
        bool duplicate=false;
        foreach(c;buffer[0..used])
            if((q[c.queryIndex].x==q[i].x&&q[c.queryIndex].y==q[i].y)||
               (o[c.originalIndex].x==o[j].x&&o[c.originalIndex].y==o[j].y))
            {duplicate=true;break;}
        if(!duplicate)buffer[used++]=LocalCorrespondence(i,j,first[i],double.nan,false);
    }
    auto matches=buffer[0..used];
    Model best;size_t bestCount;double bestError=double.infinity;
    const threshold2=parameters.residualThreshold*parameters.residualThreshold;
    if(used>=parameters.minimumInliers)
    {
        staged.outcome=PairOutcome.noMatch;
        uint state=parameters.seed;
        foreach(trial;0..parameters.trials)
        {
            if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
            const a=next(state)%used;
            size_t b=next(state)%(used-1);if(b>=a)++b;
            const qa=q[matches[a].queryIndex],qb=q[matches[b].queryIndex];
            const oa=o[matches[a].originalIndex],ob=o[matches[b].originalIndex];
            const dx=qb.x-qa.x,dy=qb.y-qa.y,den=dx*dx+dy*dy;
            if(den<16)continue;
            Model model;
            model.s=(dx*(ob.x-oa.x)+dy*(ob.y-oa.y))/den;
            model.tx=oa.x-model.s*qa.x;model.ty=oa.y-model.s*qa.y;
            if(!allowed(model,parameters))continue;
            size_t count;double sum=0;
            foreach(c;matches)
            {
                const e=error2(model,q[c.queryIndex],o[c.originalIndex]);
                if(e<=threshold2){++count;sum+=e;}
            }
            if(count>bestCount||(count==bestCount&&sum<bestError))
            {best=model;bestCount=count;bestError=sum;}
        }
        // Two bounded least-squares/refilter passes; no descriptor matching repeats.
        if(bestCount>=parameters.minimumInliers)foreach(pass;0..2)
        {
            double qx=0,qy=0,ox=0,oy=0;size_t count;
            foreach(c;matches)if(error2(best,q[c.queryIndex],o[c.originalIndex])<=threshold2)
            {const a=q[c.queryIndex],b=o[c.originalIndex];qx+=a.x;qy+=a.y;ox+=b.x;oy+=b.y;++count;}
            if(count<parameters.minimumInliers)break;
            qx/=count;qy/=count;ox/=count;oy/=count;
            double num=0,den=0;
            foreach(c;matches)if(error2(best,q[c.queryIndex],o[c.originalIndex])<=threshold2)
            {
                const a=q[c.queryIndex],b=o[c.originalIndex];
                num+=(a.x-qx)*(b.x-ox)+(a.y-qy)*(b.y-oy);
                den+=(a.x-qx)*(a.x-qx)+(a.y-qy)*(a.y-qy);
            }
            if(den<16)break;
            auto refined=Model(num/den,ox-num/den*qx,oy-num/den*qy);
            if(allowed(refined,parameters))best=refined;
        }
        if(bestCount>=parameters.minimumInliers&&allowed(best,parameters))
        {
            double xmin=double.infinity,ymin=double.infinity,xmax=-double.infinity,ymax=-double.infinity,sum=0;
            foreach(ref c;matches)
            {
                const e=error2(best,q[c.queryIndex],o[c.originalIndex]);
                c.residual=sqrt(e);c.inlier=e<=threshold2;
                if(c.inlier)
                {
                    ++staged.inlierCount;sum+=e;
                    const p=q[c.queryIndex];xmin=min(xmin,p.x);xmax=max(xmax,p.x);
                    ymin=min(ymin,p.y);ymax=max(ymax,p.y);
                }
            }
            const domain=query.domain,odomain=original.domain;
            staged.querySpanX=(xmax-xmin)/domain.width;staged.querySpanY=(ymax-ymin)/domain.height;
            const left=best.s*(domain.x-.5)+best.tx,top=best.s*(domain.y-.5)+best.ty;
            const right=best.s*(domain.x+domain.width-.5)+best.tx;
            const bottom=best.s*(domain.y+domain.height-.5)+best.ty;
            const tol=parameters.residualThreshold;
            if(staged.inlierCount>=parameters.minimumInliers&&
                staged.querySpanX>=parameters.minimumAxisSpan&&staged.querySpanY>=parameters.minimumAxisSpan&&
                staged.querySpanX*staged.querySpanY>=parameters.minimumArea&&
                left>=odomain.x-.5-tol&&top>=odomain.y-.5-tol&&
                right<=odomain.x+odomain.width-.5+tol&&bottom<=odomain.y+odomain.height-.5+tol)
            {
                staged.outcome=PairOutcome.matched;staged.scale=best.s;
                staged.translationX=best.tx;staged.translationY=best.ty;
                staged.rms=sqrt(sum/staged.inlierCount);
                staged.footprint=[MatchPoint(left,top),MatchPoint(right,top),MatchPoint(right,bottom),MatchPoint(left,bottom)];
            }
        }
    }
    staged.correspondences=matches.idup;
    if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
    output=staged;
    return MatchStatus.success();
}

/// Match an exact translated/scaled synthetic descriptor set using public UFCS calls.
@safe unittest
{
    import raster : Region2D;
    LocalKeypoint[9] q,o;float[9*128] d=0;
    foreach(i;0..9)
    {
        const x=10+(i%3)*15,y=10+(i/3)*15;
        q[i]=LocalKeypoint(x,y,1,0,.1);o[i]=LocalKeypoint(2*x+5,2*y+7,2,0,.1);
        d[i*128+i]=1;
    }
    LocalFeatures query,original;
    auto limits=MatchLimits(1_000_000,1_000_000,1000);
    assert(q[].tryLocalFeaturesOwned(d[],Region2D(0,0,50,50),"unit-sift-test",limits,query).hasValue);
    assert(o[].tryLocalFeaturesOwned(d[],Region2D(0,0,110,110),"unit-sift-test",limits,original).hasValue);
    PairEvidence result;
    assert(query.tryMatchLocalFeatures(original,PairParameters.init,limits,result).hasValue);
    assert(result.outcome==PairOutcome.matched&&result.inlierCount==9);
    assert(abs(result.scale-2)<1e-12&&abs(result.translationX-5)<1e-12);
    assert(result.footprint[0].x==4&&result.footprint[2].y==106);
}
