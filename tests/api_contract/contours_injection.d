module contours_injection;
import imagery.contours;
import raster : Region2D;
@safe void forbidden()
{
    auto fake=ContourSet(null,null,Region2D(0,0,1,1),ContourGeometry.pixelCells,0.);
}
