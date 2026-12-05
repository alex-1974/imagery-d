module matching_positive;
import imagery.matching.features;
import imagery.matching.pair;
import imagery.matching.sift;
import raster : RasterView, Region2D;

@safe LocalFeatures owned(scope RasterView!ubyte source,scope RasterView!ubyte validity)
{
    SiftWorkspace workspace;LocalFeatures features;
    auto status=source.trySiftOwned(Region2D(0,0,32,32),SiftParameters(1024,64),
        MatchLimits(100_000,100_000),workspace,features,validity);
    return features; // Snapshot does not borrow source, mask, callback or workspace.
}
@safe void pair(scope LocalFeatures query,scope LocalFeatures original)
{
    PairEvidence evidence;
    auto status=query.tryMatchLocalFeatures(original,PairParameters.init,
        MatchLimits(100_000,100_000,100_000),evidence);
    auto retained=query.points;auto descriptors=query.descriptors;
}
@safe LocalFeatures floats(scope RasterView!float source)
{
    SiftWorkspace workspace;LocalFeatures features;
    auto status=source.trySiftOwned(Region2D(0,0,32,32),SiftParameters(1024,64),
        MatchLimits(100_000,100_000),workspace,features);
    return features;
}
