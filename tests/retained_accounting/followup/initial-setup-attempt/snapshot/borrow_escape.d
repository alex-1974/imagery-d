module borrow_escape;
import owned_generation_delivery;
import raster : RasterView;
import color : SRgba8;
@safe RasterView!SRgba8 forbidden(ref GenerationDelivery delivery)
{
    RasterView!SRgba8 escaped;
    delivery.withView((scope RasterView!SRgba8 view) @safe {escaped=view;return true;});
    return escaped;
}
