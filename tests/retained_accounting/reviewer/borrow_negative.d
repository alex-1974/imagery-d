module review.borrow_negative;
import raster.backing : RasterLease;
@safe auto bad(RasterLease!ubyte localOwner) { return localOwner.view(); }
