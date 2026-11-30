module mosaic_positive;
import imagery.mosaic.multiresolution;
import imagery.result : Result;
import raster : RasterView;

static assert(Result!(MosaicFrame,MosaicError).init.isEmpty);
static assert(MosaicFilter.init==MosaicFilter.unspecified);

@safe Result!(MosaicFrame,MosaicError) assemble(scope const MosaicSource[] input,
    scope ref const MosaicRequest options, out MosaicMetrics receipt)
{
    return tryAssembleMosaicOwned(sources:input,request:options,metrics:receipt);
}

// The positive consumer uses the same scoped arguments as the rejected escape.
@safe bool inspect(scope RasterView!ubyte rgba,scope RasterView!ubyte validity)
{
    ubyte value;
    return rgba.trySample(0,0,0,value);
}

@safe void retainResult(ref MosaicFrame frame)
{
    auto aliasOfOutput=frame;
    assert(aliasOfOutput.region==frame.region);
}
