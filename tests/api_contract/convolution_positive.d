module convolution_positive;
import imagery.convolution;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
import std.meta : AliasSeq;
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
    @safe void admitted(scope RasterView!T source,scope RasterView!ubyte selection,scope RasterView!ubyte validity)
    {
        double[3] taps=[1,2,1];bool[3] flags=[true,true,true];auto limits=ImageOperationLimits(10000,100000);
        auto direct=ConvolutionKernel(3,1,taps[]);ConvolutionPlan plan;ConvolutionWorkspace workspace;
        auto prepared=direct.tryPrepareConvolution(FilterPlanLimits(4096,8192),plan);
        auto copy=plan;
        auto status=source.tryConvolveOwned(Region2D(0,0,2,2),flags[],copy,SpatialFilterOptions.init,limits,workspace,selection,validity);
        auto once=tryConvolveOwned(source,Region2D(0,0,2,2),flags[],SeparableKernel(taps[],taps[]),SpatialFilterOptions.init,limits);
        UnsharpPlan gaussian;auto ready=UnsharpKernel(1,3).tryPrepareUnsharp(FilterPlanLimits(4096,8192),gaussian);
        auto sharpened=source.tryUnsharpMaskOwned(Region2D(0,0,2,2),flags[],gaussian,UnsharpOptions.init,SpatialFilterOptions.init,limits,workspace);
        auto options=UnsharpOptions.init;options.mode=UnsharpMode.luminance;options.units=UnsharpThresholdUnits.normalized;options.transfer=UnsharpTransfer.srgb;
        auto luma=source.tryUnsharpMaskOwned(Region2D(0,0,2,2),flags[],UnsharpKernel(1,3),options,SpatialFilterOptions.init,limits);
    }
}
