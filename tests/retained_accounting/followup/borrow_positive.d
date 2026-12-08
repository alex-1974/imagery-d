module borrow_positive;
import owned_generation_delivery;
import raster : RasterView;
import color : SRgba8;
@safe bool allowed(ref GenerationDelivery delivery) {
    return delivery.withView((scope RasterView!SRgba8 frame) @safe {
        SRgba8 sample;return frame.trySample(0,0,0,sample);
    });
}
