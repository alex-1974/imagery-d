module raster_ops_positive;
import imagery.raster_ops;
import imagery.result : Result;
import raster : RasterView, RasterLease, Region2D;
import std.meta : AliasSeq;
@safe void admitted(scope RasterView!ubyte source,scope RasterView!ubyte selection,scope RasterView!ubyte validity)
{
    bool[3] channels=[true,true,false];
    const roi=Region2D(0,0,2,2);
    auto limits=ImageOperationLimits(4096,4096);
    const ordinary=tryGaussianBlurOwned(source,roi,channels[],1,ImageSampleDomain.normalized,limits,selection,validity);
    const ufcs=source.tryGaussianBlurOwned(roi,channels[],1,ImageSampleDomain.normalized,limits,selection,validity);
    const mapped=source.tryResizeNearestOwned(roi,3,3,limits,validity);
}
@safe Result!(RasterLease!float,RasterImageError) owned(scope RasterView!float source)
{
    bool[1] affected=[true];
    return source.tryGaussianBlurOwned(Region2D(0,0,2,2),affected[],1,
        ImageSampleDomain.raw,ImageOperationLimits(4096,4096));
}
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
    @safe Result!(RasterLease!T,RasterImageError) resized(scope RasterView!T source)
    { return source.tryResizeNearestOwned(Region2D(0,0,2,2),3,3,ImageOperationLimits(4096,0)); }
}
@safe void unsupported()
{
    bool[1] affected=[true];
    static assert(!__traits(compiles,RasterView!double.init.tryGaussianBlurOwned(
        Region2D(0,0,2,2),affected[],1,ImageSampleDomain.raw,ImageOperationLimits(4096,4096))));
    static assert(!__traits(compiles,RasterView!float.init.tryResizeNearestOwned(
        Region2D(0,0,2,2),3,3,ImageOperationLimits(4096,0),RasterView!float.init)));
}
