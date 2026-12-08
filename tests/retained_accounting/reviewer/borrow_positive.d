module review.borrow_positive;
import raster.backing : RasterLease;
@safe void good() { RasterLease!ubyte localOwner; scope auto view = localOwner.view(); }
