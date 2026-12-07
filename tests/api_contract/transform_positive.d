module transform_positive;
import imagery.transform;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
import std.meta : AliasSeq;
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
    @safe void admitted(scope RasterView!T source,scope RasterView!ubyte validity)
    {
        auto limits=ImageOperationLimits(4096,65536);auto roi=Region2D(0,0,3,2);
        auto rotated=source.tryOrientOwned(roi,ImageOrientation.clockwise90,limits);
        ImageHomography matrix;WarpGrid grid;
        auto geometry=roi.tryOrientationGeometry(ImageOrientation.flipX,matrix,grid);
        WarpRequest request;request.source=roi;request.forward=matrix;request.grid=grid;
        WarpPlan plan;auto prepare=request.tryPrepareWarp(plan);auto copied=plan;
        WarpWorkspace workspace;
        auto ordinary=tryWarpOwned(source,copied,WarpOptions.init,limits);
        auto ufcs=source.tryWarpOwned(copied,WarpOptions.init,limits,workspace,Region2D(0,0,1,1),validity);
    }
}
