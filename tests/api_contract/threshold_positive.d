module threshold_positive;
import imagery.threshold;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
import std.meta : AliasSeq;
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
    @safe void admitted(scope RasterView!T source,scope RasterView!ubyte estimation,scope RasterView!ubyte application,scope RasterView!ubyte validity)
    {
        const roi=Region2D(0,0,2,2);auto limits=ImageOperationLimits(10000,100000);ThresholdInput input;
        auto fixed=source.tryThresholdOwned(roi,input,ThresholdPredicate.init,limits,ThresholdMissing.exclude,application,validity);
        ThresholdWorkspace workspace;auto estimate=source.tryEstimateOtsu(roi,input,OtsuOptions.init,limits,workspace,estimation,validity);
        auto mask=source.tryAdaptiveThresholdOwned(roi,input,AdaptiveThresholdOptions.init,limits,workspace,estimation,application,validity);
        auto field=tryAdaptiveThresholdFieldOwned(source,roi,input,AdaptiveThresholdOptions.init,limits,estimation,application,validity);
        input.signal=ThresholdSignal.srgbLuminance;auto color=source.tryThresholdOwned(roi,input,ThresholdPredicate.init,limits);
        ulong[3] histogram=[1,0,1];auto split=histogram[].tryEstimateOtsu(lower:0,upper:3);
    }
}
