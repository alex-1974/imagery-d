module convolution_unsupported;
import imagery.convolution;
import imagery.raster_ops;
import raster;
@safe void forbidden(){bool[1] a=[true];double[1] k=[1];auto r=RasterView!uint.init.tryConvolveOwned(Region2D(0,0,1,1),a[],ConvolutionKernel(1,1,k[]),SpatialFilterOptions.init,ImageOperationLimits(4096,4096));}
