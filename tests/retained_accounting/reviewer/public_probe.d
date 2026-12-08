module review.public_probe;
import raster.owned_resource : OwnedByteResource, tryAdoptMallocResource;
import raster.backing : RasterLease;
import raster.import_owned : tryImportOwnedRaster;
import raster.byte_layout : PlaneByteLayout;
import raster.region : Region2D;
@system void probe(void* p) {
    OwnedByteResource r;
    assert(tryAdoptMallocResource(p, 16, r));
    RasterLease!ubyte lease;
    const PlaneByteLayout[1] layout = [PlaneByteLayout(0, 4, 1)];
    assert(tryImportOwnedRaster!ubyte(r, layout[], Region2D(0, 0, 4, 4), lease).ok);
}
