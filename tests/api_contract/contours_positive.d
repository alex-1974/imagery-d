module contours_positive;
import imagery.contours;
import imagery.contour_geometry;
import imagery.threshold : ThresholdInput;
import imagery.mask_topology : MaskInput;
import raster : RasterView,Region2D;
@safe void admitted(scope RasterView!ubyte mask,scope RasterView!uint labels,scope RasterView!double field)
{
    const roi=Region2D(0,0,2,2);auto limits=ContourLimits(10000,100000,1000,100);
    auto rings=mask.tryMaskContoursOwned(roi,MaskInput.init,limits);
    auto polygons=labels.tryLabelContoursOwned(roi,0,limits);
    auto lines=field.tryIsolinesOwned(roi,ThresholdInput.init,IsolineOptions.init,limits);
    if(rings.hasValue)
    {
        auto source=rings.value();immutable(ContourVertex)[] retained=source.vertices;
        auto adapted=source.trySimplifyContoursOwned(.2,limits);
    }
}
