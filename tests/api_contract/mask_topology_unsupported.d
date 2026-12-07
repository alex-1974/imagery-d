module mask_topology_unsupported;
import imagery.mask_topology;
import imagery.raster_ops;
import raster;
@safe void forbidden(scope RasterView!float source)
{auto result=source.trySkeletonizeOwned(Region2D(0,0,1,1),MaskInput.init,ImageOperationLimits(4096,4096));}
