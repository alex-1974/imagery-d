module ranges_tiles_escape;
import imagery.ranges;
import raster : RasterView,Region2D;
ImageSamples!float escaped;
@safe void invalid(scope RasterView!float source) {
 const status=source.withImageTiles(0,Region2D(0,0,1,1),2,2,
  (scope ImageTiles!float values) @safe { escaped=values.front[0 .. $]; });
}
