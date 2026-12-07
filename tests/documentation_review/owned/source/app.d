// Independent consumer probes derived from public guides and Ddoc only.
import imagery.resize;
import imagery.convolution;
import imagery.transform;
import imagery.threshold;
import imagery.raster_ops : ImageOperationLimits, RasterImageError, ImageSampleDomain;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import std.exception : enforce;
import std.stdio : writeln;
import std.math : isNaN;

size_t checks;
void check(bool condition, string message) @safe { ++checks; enforce(condition, message); }

RasterLease!T pixels(T)(size_t w, size_t h, size_t planes, scope const(T)[] values) @trusted
{
    import core.stdc.stdlib : malloc, free;
    enforce(values.length == w*h*planes);
    auto memory = cast(T*)malloc(values.length*T.sizeof); enforce(memory !is null);
    memory[0..values.length] = values;
    OwnedByteResource resource;
    if (!tryAdoptMallocResource(memory,values.length*T.sizeof,resource)) {free(memory);enforce(false);}
    auto layout = new PlaneByteLayout[planes];
    foreach(c;0..planes) layout[c]=PlaneByteLayout(c*T.sizeof,w*planes*T.sizeof,planes*T.sizeof);
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(resource,layout,Region2D(0,0,w,h),owner).ok);
    return owner;
}
T at(T)(scope RasterView!T view,size_t x,size_t y,size_t plane=0) @safe
{ T value;enforce(view.trySample(plane,x,y,value));return value; }

void main() @safe
{
    auto input=pixels!ubyte(3,2,1,[cast(ubyte)10,20,30,40,50,60]);
    const roi=Region2D(0,0,3,2);
    auto limits=ImageOperationLimits(4096,1_000_000);
    {
        ResizePlan empty;ResizeWorkspace workspace;
        check(!empty.initialized&&empty.width==0&&workspace.payloadBytes==0,"resize init");
        auto invalid=input.view.tryResizeOwned(roi,empty,ResizeOptions.init,limits,workspace);
        check(invalid.hasError&&invalid.error()==RasterImageError.invalidParameter,"unprepared resize");
        auto request=ResizePlanRequest(3,2,6,4,ResizeFilter.nearest,true,4096,8192);
        check(request.tryPrepareResize(empty).hasValue,"prepare resize UFCS");
        auto copy=empty;request.width=0;
        check(request.tryPrepareResize(empty).hasError&&empty.width==6,"resize ref preserved");
        empty=ResizePlan.init;check(copy.initialized,"plan copy owns coefficients");
        auto partition=input.view.tryResizeOwned(roi,copy,ResizeOptions.init,limits,workspace,Region2D(2,2,2,1));
        check(partition.hasValue,"resize partition");auto owned=partition.value();
        check(owned.view.width==2&&at(owned.view,0,0)==50,"resize local origin");
        auto shortBudget=input.view.tryResizeOwned(roi,3,2,ResizeFilter.nearest,ResizeOptions.init,ImageOperationLimits.init);
        check(shortBudget.hasError&&shortBudget.error()==RasterImageError.budgetExceeded,"resize zero budget");
        ThumbnailRequest thumb=ThumbnailRequest(2,2);thumb.fit=ThumbnailFit.pad;
        ThumbnailGeometry geometry;auto t=input.view.tryThumbnailOwned(roi,thumb,ResizeOptions.init,limits,geometry);
        check(t.hasValue&&geometry.width==2&&geometry.height==2,"thumbnail geometry");
        const previous=geometry;thumb.width=0;
        auto failedThumb=input.view.tryThumbnailOwned(roi,thumb,ResizeOptions.init,limits,geometry);
        check(failedThumb.hasError&&geometry==previous,"thumbnail ref preserved");
        OverviewSize[2] grids=[OverviewSize(2,1),OverviewSize(1,1)];
        RasterLease!ubyte retained;size_t delivered=99;
        auto prefix=input.view.tryGenerateOverviews(roi,grids[],ResizeFilter.nearest,ResizeOptions.init,limits,
            (size_t index,RasterLease!ubyte level) @safe {retained=level;return false;},delivered);
        check(prefix.hasError&&prefix.error()==RasterImageError.cancelled&&delivered==1,"overview false prefix");
        check(retained.view.width==2&&at(retained.view,0,0)==40,"retained overview after cancellation");
        auto aborted=limits;aborted.cancelled=() @safe {return true;};
        auto cancelled=input.view.tryResizeOwned(roi,3,2,ResizeFilter.nearest,ResizeOptions.init,aborted);
        check(cancelled.hasError&&cancelled.error()==RasterImageError.cancelled,"resize cancellation");
    }
    {
        bool[1] affected=[true];double[1] weights=[1];
        auto kernel=ConvolutionKernel(1,1,weights[]);ConvolutionPlan plan;ConvolutionWorkspace workspace;
        check(!plan.initialized&&workspace.payloadBytes==0,"convolution init");
        check(kernel.tryPrepareConvolution(FilterPlanLimits(128,256),plan).hasValue,"prepare convolution UFCS");
        weights[0]=0;
        auto result=input.view.tryConvolveOwned(roi,affected[],plan,SpatialFilterOptions.init,limits,workspace);
        check(result.hasValue,"prepared convolution");auto owner=result.value();
        check(at(owner.view,2,1)==60,"coefficient snapshot unaffected by mutation");
        auto old=plan;kernel.width=0;
        check(kernel.tryPrepareConvolution(FilterPlanLimits(128,256),plan).hasError&&plan.width==old.width,"convolution ref preserved");
        auto noBudget=input.view.tryConvolveOwned(roi,affected[],ConvolutionKernel(1,1,[1.]),SpatialFilterOptions.init,ImageOperationLimits.init);
        check(noBudget.hasError&&noBudget.error()==RasterImageError.budgetExceeded,"convolution zero budget");
        UnsharpOptions sharp;sharp.amount=0;
        auto identity=input.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel.init,sharp,SpatialFilterOptions.init,ImageOperationLimits(6,0));
        check(identity.hasValue,"amount-zero unsharp no scratch");auto original=identity.value();
        check(at(original.view,1,1)==50,"unsharp identity");
    }
    {
        auto oriented=input.view.tryOrientOwned(roi,ImageOrientation.clockwise90,ImageOperationLimits(6,0));
        check(oriented.hasValue,"successful orient UFCS");auto owner=oriented.value();
        check(owner.view.width==2&&owner.view.height==3&&at(owner.view,0,0)==40&&at(owner.view,1,2)==30,"exact orientation");
        WarpRequest request;request.source=roi;request.expand=true;WarpPlan plan;WarpWorkspace workspace;
        check(!plan.initialized&&workspace.payloadBytes==0,"warp init");
        check(request.tryPrepareWarp(plan).hasValue,"prepare warp UFCS");
        WarpOptions options;options.filter=ResizeFilter.nearest;options.border=FilterBorder.replicate;
        auto transformed=input.view.tryWarpOwned(plan,options,limits,workspace,Region2D(1,1,2,1));
        check(transformed.hasValue,"successful warp UFCS");auto crop=transformed.value();
        check(crop.view.width==2&&at(crop.view,0,0)==50&&at(crop.view,1,0)==60,"warp partition local origin");
        request.forward.matrix[]=0;auto old=plan;
        check(request.tryPrepareWarp(plan).hasError&&plan.grid==old.grid,"warp ref preserved");
        ImageHomography rotation;rotation.matrix[2]=9;
        check(tryRotationHomography(double.nan,1,1,rotation).hasError&&rotation.matrix==ImageHomography.init.matrix,"rotation out reset");
        auto capped=input.view.tryWarpOwned(plan,options,ImageOperationLimits.init);
        check(capped.hasError&&capped.error()==RasterImageError.budgetExceeded,"warp zero budget");
    }
    {
        check(OtsuEstimate.init.samples==0&&isNaN(OtsuEstimate.init.threshold),"Otsu init");
        auto fixed=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate(ThresholdComparison.greater,30),ImageOperationLimits(12,0));
        check(fixed.hasValue,"fixed threshold zero scratch");auto mask=fixed.value();
        check(mask.view.planeCount==2&&at(mask.view,0,0,ThresholdPlane.value)==0&&at(mask.view,0,0,ThresholdPlane.validity)==255,"valid background encoding");
        check(at(mask.view,0,1,ThresholdPlane.value)==255,"threshold foreground");
        auto capped=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate.init,ImageOperationLimits(6,0));
        check(capped.hasError&&capped.error()==RasterImageError.budgetExceeded,"threshold budget includes two planes");
        ThresholdWorkspace workspace;check(workspace.payloadBytes==0,"threshold workspace init");
        OtsuOptions opts;opts.bins=2;
        auto estimate=input.view.tryEstimateOtsu(roi,ThresholdInput.init,opts,limits,workspace);
        check(estimate.hasValue&&estimate.value().samples==6,"raster Otsu UFCS");
        ulong[3] histogram=[1,0,1];auto supplied=histogram[].tryEstimateOtsu(0,3);
        check(supplied.hasValue&&supplied.value().threshold==0.5&&supplied.value().splitBin==0,"supplied Otsu UFCS");
        AdaptiveThresholdOptions local;local.radius=0;
        auto adapted=input.view.tryAdaptiveThresholdOwned(roi,ThresholdInput.init,local,limits,workspace);
        check(adapted.hasValue,"adaptive mean UFCS with init-unused R");auto binary=adapted.value();
        check(at(binary.view,0,0,ThresholdPlane.value)==0&&at(binary.view,0,0,ThresholdPlane.validity)==255,"strict adaptive decision");
        auto fieldResult=input.view.tryAdaptiveThresholdFieldOwned(roi,ThresholdInput.init,local,limits,workspace);
        check(fieldResult.hasValue,"adaptive field UFCS");auto field=fieldResult.value();
        check(field.view.planeCount==2&&at(field.view,1,1,ThresholdPlane.value)==50&&at(field.view,1,1,ThresholdPlane.validity)==1,"field units and validity");
        local.method=AdaptiveThresholdMethod.sauvola;
        auto missingR=input.view.tryAdaptiveThresholdOwned(roi,ThresholdInput.init,local,limits);
        check(missingR.hasError&&missingR.error()==RasterImageError.invalidParameter,"Sauvola requires R");
        local.dynamicRange=128;auto sauvola=input.view.tryAdaptiveThresholdOwned(roi,ThresholdInput.init,local,limits);
        check(sauvola.hasValue,"explicit Sauvola R");
        auto floats=pixels!float(1,1,1,[255.0f]);ThresholdInput normalized;normalized.domain=ImageSampleDomain.normalized;
        auto excluded=floats.view.tryThresholdOwned(Region2D(0,0,1,1),normalized,ThresholdPredicate.init,limits);
        check(excluded.hasValue,"normalized domain-invalid sample excluded by default");auto invalid=excluded.value();
        check(at(invalid.view,0,0,ThresholdPlane.validity)==0,"excluded float validity");
        auto rejected=floats.view.tryThresholdOwned(Region2D(0,0,1,1),normalized,ThresholdPredicate.init,limits,ThresholdMissing.reject);
        check(rejected.hasError&&rejected.error()==RasterImageError.invalidSample,"normalized reject");
        auto throwing=limits;throwing.cancelled=() @safe {throw new Exception("consumer cancellation query");};
        bool caught;try {auto r=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate.init,throwing);}
        catch(Exception e){caught=e.msg=="consumer cancellation query";}
        check(caught,"callback exception propagated");
    }
    {
        const rgbROI=Region2D(0,0,1,1);
        auto bright=pixels!float(1,1,3,[255.0f,0.0f,0.0f]);
        ResizeOptions color;color.pixels=ResizePixels.srgbRgb;
        auto raw=bright.view.tryResizeOwned(rgbROI,1,1,ResizeFilter.nearest,ResizeOptions.init,limits);
        check(raw.hasValue,"raw float 255 accepted");
        auto invalidColor=bright.view.tryResizeOwned(rgbROI,1,1,ResizeFilter.nearest,color,limits);
        check(invalidColor.hasError&&invalidColor.error()==RasterImageError.invalidSample,"float color 255 rejected");
        auto unit=pixels!float(1,1,3,[1.0f,0.0f,0.0f]);
        auto validColor=unit.view.tryResizeOwned(rgbROI,1,1,ResizeFilter.nearest,color,limits);
        check(validColor.hasValue,"unit float color accepted");
        auto bytes=pixels!ubyte(1,1,3,[cast(ubyte)255,0,0]);
        auto byteColor=bytes.view.tryResizeOwned(rgbROI,1,1,ResizeFilter.nearest,color,limits);
        check(byteColor.hasValue,"byte color 255 accepted");
        WarpRequest request;request.source=rgbROI;request.expand=true;WarpPlan plan;
        check(request.tryPrepareWarp(plan).hasValue,"prepare color warp");
        WarpOptions warp;warp.samples=color;warp.filter=ResizeFilter.nearest;
        auto invalidWarp=bright.view.tryWarpOwned(plan,warp,limits);
        check(invalidWarp.hasError&&invalidWarp.error()==RasterImageError.invalidSample,"warp shares float color unit domain");
    }
    {
        auto data=pixels!ubyte(2,1,1,[cast(ubyte)0,255]);
        auto application=pixels!ubyte(2,1,1,[cast(ubyte)0,255]);
        auto result=data.view.tryThresholdOwned(Region2D(0,0,2,1),ThresholdInput.init,
            ThresholdPredicate.init,limits,ThresholdMissing.exclude,application.view);
        check(result.hasValue,"binary application accepted");auto mask=result.value();
        check(at(mask.view,0,0,ThresholdPlane.validity)==0&&at(mask.view,1,0,ThresholdPlane.validity)==255,"application distinct from valid background");
        auto fractional=pixels!ubyte(2,1,1,[cast(ubyte)128,255]);
        auto rejected=data.view.tryThresholdOwned(Region2D(0,0,2,1),ThresholdInput.init,
            ThresholdPredicate.init,limits,ThresholdMissing.exclude,fractional.view);
        check(rejected.hasError&&rejected.error()==RasterImageError.invalidMask,"fractional application rejected");
    }
    RasterLease!ubyte kept;
    {
        auto temporary=pixels!ubyte(1,1,1,[cast(ubyte)77]);
        auto result=temporary.view.tryOrientOwned(Region2D(0,0,1,1),ImageOrientation.identity,ImageOperationLimits(1,0));
        check(result.hasValue,"independent owner creation");kept=result.value();
        bool writable;scope auto view=temporary.tryWritableView(writable);
        check(writable&&view.trySetSample(0,0,0,cast(ubyte)99),"source still independently writable");
        check(at(kept.view,0,0)==77,"output does not alias source edits");
    }
    check(at(kept.view,0,0)==77,"returned owner survives source/result scope");
    check(at(input.view,0,0)==10&&at(input.view,2,1)==60,"source preserved");
    writeln("PASS: ",checks," consumer contract checks");
}
