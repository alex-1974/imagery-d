module mask_topology_positive;
import imagery.mask_topology;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
@safe void admitted(scope RasterView!ubyte source,scope RasterView!ubyte mask)
{
    const roi=Region2D(0,0,2,2);auto limits=ImageOperationLimits(10000,100000);
    auto distance=source.tryDistanceTransformOwned(roi,MaskInput.init,DistanceOptions.init,limits);
    auto thin=source.trySkeletonizeOwned(roi,MaskInput.init,limits);
    auto clean=source.tryCleanMaskOwned(roi,MaskInput.init,MaskCleanupOptions.init,limits);
    auto reconstruct=source.tryReconstructMaskOwned(mask,roi,MaskInput.init,MaskInput.init,MaskReconstruction.dilation,MaskConnectivity.eight,limits);
    MaskOffset[2] footprint=[MaskOffset(0,0),MaskOffset(1,0)];
    auto morphology=source.tryMaskMorphologyOwned(roi,MaskInput.init,footprint[],MaskMorphology.dilate,limits);
}
