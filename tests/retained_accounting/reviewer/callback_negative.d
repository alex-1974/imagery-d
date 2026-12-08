module review.callback_negative;
import raster.owned_resource : OwnedByteResource, tryAdoptResourceEntryAssumeOwned;
import raster.resource : ResourceEntry, ResourceAccess;
void release(void* context, void* base, size_t bytes) nothrow @nogc {}
void probe(void* memory) {
    OwnedByteResource resource;
    auto raw = ResourceEntry(memory, 16, null, &release, ResourceAccess.readWrite);
    assert(tryAdoptResourceEntryAssumeOwned(raw, resource));
}
