/++ Internal exact Otsu count arithmetic; applications use imagery.threshold. +/
module imagery.threshold_histogram;
import imagery.result : Result;
import imagery.raster_ops : RasterImageError,ImageOperationLimits;
import std.math : abs;
@safe:
// With <=2^64-1 observations and <=65536 bins, the largest score
// cross-product needs <=416 bits. Sixteen base-2^32 limbs suffice.
private struct Integer
{
    uint[16] limb;
    static Integer from(ulong v) pure nothrow @nogc
    {Integer a;a.limb[0]=cast(uint)v;a.limb[1]=cast(uint)(v>>32);return a;}
    size_t used() const pure nothrow @nogc
    {size_t n=16;while(n&&!limb[n-1])--n;return n;}
    int compare(scope const Integer b) const pure nothrow @nogc
    {foreach_reverse(i;0..16){if(limb[i]<b.limb[i])return -1;if(limb[i]>b.limb[i])return 1;}return 0;}
    Integer add(scope const Integer b) const pure nothrow @nogc
    {Integer r;ulong carry=0;foreach(i;0..16){const v=cast(ulong)limb[i]+b.limb[i]+carry;r.limb[i]=cast(uint)v;carry=v>>32;}assert(!carry);return r;}
    Integer subtract(scope const Integer b) const pure nothrow @nogc
    {Integer r;ulong borrow=0;foreach(i;0..16){const a=cast(ulong)limb[i],v=cast(ulong)b.limb[i]+borrow;r.limb[i]=cast(uint)(a-v);borrow=a<v;}assert(!borrow);return r;}
    Integer times(scope const Integer b) const pure nothrow @nogc
    {
        Integer r;const n=used,m=b.used;
        foreach(i;0..n){ulong carry=0;foreach(j;0..m){assert(i+j<16);const v=cast(ulong)limb[i]*b.limb[j]+r.limb[i+j]+carry;r.limb[i+j]=cast(uint)v;carry=v>>32;}
            if(carry){assert(i+m<16);r.limb[i+m]=cast(uint)carry;}}
        return r;
    }
    double floating() const pure nothrow @nogc
    {double value=0;foreach_reverse(v;limb)value=value*4294967296.0+v;return value;}
}
package(imagery) struct OtsuSplit
{
    ulong samples;
    size_t index;
    bool degenerate;
}
package(imagery) Result!(void,RasterImageError) histogramSplit(scope const(ulong)[] counts,
    scope ImageOperationLimits limits,out OtsuSplit output)
{
    alias R=Result!(void,RasterImageError);
    if(counts.length<2||counts.length>65536)return R.failure(RasterImageError.invalidParameter);
    Integer weighted;ulong total=0;size_t first=counts.length,occupied=0;
    foreach(i,c;counts)
    {
        if(i%256==0&&limits.cancelled !is null&&limits.cancelled())return R.failure(RasterImageError.cancelled);
        if(c>ulong.max-total)return R.failure(RasterImageError.invalidParameter);
        total+=c;weighted=weighted.add(Integer.from(c).times(Integer.from(i)));
        if(c){if(first==counts.length)first=i;++occupied;}
    }
    if(!total)return R.failure(RasterImageError.invalidSample);
    output=OtsuSplit(total,first,occupied==1);
    Integer prefix,bestNumerator;ulong left=0,bestLeft=0;double best=0;
    foreach(i;0..counts.length-1)
    {
        if(i%256==0&&limits.cancelled !is null&&limits.cancelled())return R.failure(RasterImageError.cancelled);
        if(!counts[i])continue;
        left+=counts[i];if(left==total)break;
        prefix=prefix.add(Integer.from(counts[i]).times(Integer.from(i)));
        const numerator=weighted.times(Integer.from(left)).subtract(prefix.times(Integer.from(total)));
        const value=numerator.floating,score=(value/left)*(value/(total-left));
        bool better=!bestLeft;
        if(bestLeft)
        {
            // Integer-to-double conversion has <=5 relevant rounding steps;
            // two divisions/product add three. This conservative relative
            // filter covers both scores; ambiguous comparisons are exact.
            const bound=64*double.epsilon*(abs(score)+abs(best));
            if(score>best+bound)better=true;
            else if(score>=best-bound)
            {
                const candidate=numerator.times(numerator).times(Integer.from(bestLeft)).times(Integer.from(total-bestLeft));
                const previous=bestNumerator.times(bestNumerator).times(Integer.from(left)).times(Integer.from(total-left));
                better=candidate.compare(previous)>0; // Equal keeps the lowest split.
            }
        }
        if(better){bestLeft=left;best=score;bestNumerator=numerator;output.index=i;}
    }
    if(limits.cancelled !is null&&limits.cancelled())return R.failure(RasterImageError.cancelled);
    return R.success();
}
@safe unittest
{
    import std.exception : enforce;
    ulong[4] counts=[1,1,1,1];OtsuSplit split;
    enforce(histogramSplit(counts[],ImageOperationLimits.init,split).hasValue&&split.index==1);
    ulong[3] tie=[1,0,1];enforce(histogramSplit(tie[],ImageOperationLimits.init,split).hasValue&&split.index==0);
    ulong[2] overflow=[ulong.max,1];enforce(histogramSplit(overflow[],ImageOperationLimits.init,split).error()==RasterImageError.invalidParameter);
}
