module resize_positive;
import imagery.resize;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,RasterLease,Region2D;
import std.meta : AliasSeq;
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
    @safe void admitted(scope RasterView!T source,scope RasterView!ubyte mask)
    {
        auto limits=ImageOperationLimits(4096,65536);const roi=Region2D(0,0,3,3);
        auto ordinary=tryResizeOwned(source,roi,2,2,ResizeFilter.area,ResizeOptions.init,limits);
        auto ufcs=source.tryResizeOwned(roi,2,2,ResizeFilter.lanczos3,ResizeOptions.init,limits,true,mask);
        ResizePlan plan;ResizeWorkspace workspace;
        auto request=ResizePlanRequest(3,3,2,2,ResizeFilter.area,true,4096,8192);
        auto prepared=request.tryPrepareResize(plan);auto copied=plan;
        auto partition=source.tryResizeOwned(roi,copied,ResizeOptions.init,limits,workspace,Region2D(1,0,1,2),mask);
        ThumbnailGeometry geometry;auto thumb=source.tryThumbnailOwned(roi,ThumbnailRequest(2,2),ResizeOptions.init,limits,geometry,mask);
        OverviewSize[2] grids=[OverviewSize(2,2),OverviewSize(1,1)];size_t delivered;RasterLease!T retained;
        auto overviews=source.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,limits,
            (size_t i,RasterLease!T owner) @safe {retained=owner;return true;},delivered);
    }
}
