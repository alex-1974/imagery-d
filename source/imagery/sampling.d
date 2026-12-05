/++ Internal exact same-extent sampling coordinates shared by raster and mosaic adapters. +/
module imagery.sampling;
import std.algorithm : min, max;
import core.int128 : Cent, mul, udivmod;
package(imagery):

size_t nearestAxis(size_t index,size_t target,size_t source) @safe pure nothrow @nogc
{
    Cent a,b,d,r;
    a.lo=2*cast(ulong)index+1;b.lo=cast(ulong)source;d.lo=2*cast(ulong)target;
    return cast(size_t)udivmod(mul(a,b),d,r).lo;
}

// Qualified mosaic coordinate recipe, bounded to 2^30 on each axis.
void linearAxis(size_t x,size_t source,size_t target,
    out size_t low,out size_t high,out double fraction) @safe pure nothrow @nogc
{
    const denominator=2UL*target;
    const numerator=cast(long)((2UL*x+1)*source)-cast(long)target;
    fraction=0;
    if(numerator<=0){low=high=0;return;}
    if(cast(ulong)numerator>=(source-1)*denominator){low=high=source-1;return;}
    low=cast(size_t)(numerator/denominator);
    const remainder=numerator%denominator;
    high=low+(remainder!=0);fraction=cast(double)remainder/denominator;
}

double areaOverlapWeight(size_t x,size_t source,size_t target,size_t sample)
@safe pure nothrow @nogc
{
    return cast(double)(min((cast(ulong)x+1)*source,(cast(ulong)sample+1)*target)-
        max(cast(ulong)x*source,cast(ulong)sample*target))/source;
}

@safe pure nothrow @nogc unittest
{
    assert(nearestAxis(0,2,3)==0&&nearestAxis(1,2,3)==2);
    assert(nearestAxis(0,1,2)==1);
    size_t lo,hi;double f;
    linearAxis(1,3,2,lo,hi,f);assert(lo==1&&hi==2&&f==.75);
    assert(areaOverlapWeight(0,3,2,0)==2.0/3&&areaOverlapWeight(0,3,2,1)==1.0/3);
    static if(size_t.sizeof==8){enum n=cast(size_t)1<<62;assert(nearestAxis(n-1,n,n)==n-1);}
}
