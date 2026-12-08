module raw_escape;
import owned_generation_delivery;
import raster : RasterLease;
import color : SRgba8;
@safe RasterLease!SRgba8 forbidden(ref GenerationDelivery delivery){return delivery.lease_;}
