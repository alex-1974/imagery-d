module matching_unsupported;
import imagery.matching.features;
import imagery.matching.sift;
import raster : RasterView, Region2D;
@safe void forbidden(scope RasterView!double source)
{
    SiftWorkspace workspace;LocalFeatures features;
    auto status=source.trySiftOwned(Region2D(0,0,32,32),SiftParameters(1024,64),
        MatchLimits(100_000,100_000),workspace,features);
}
