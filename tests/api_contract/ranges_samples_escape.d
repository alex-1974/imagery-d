module ranges_samples_escape;
import imagery.ranges;
import raster : RasterView,Region2D;
ImageSamples!float escaped;
@safe void invalid(scope RasterView!float source) {
 const status=source.withImageSamples(0,Region2D(0,0,1,1),
  (scope ImageSamples!float values) @safe { escaped=values.save; });
}
