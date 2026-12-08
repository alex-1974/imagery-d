// Compile strictly with DMD -de. Do not infer safety from ordinary-mode
// __traits(compiles): transitional deprecations still count as compilable.
module result_storage_canary;
import error_d : Result;
import raster.backing : RasterLease;

enum Error : ubyte { rejected }
template verify(Sample)
{
    alias R = Result!(RasterLease!Sample, Error);
    enum upstreamSafe = __traits(compiles, () @safe {
        RasterLease!Sample owner;
        auto result = R.success(owner);
    });
    static if (__VERSION__ < 2113)
        static assert(upstreamSafe, "Requalify the direct owner-result constructor");
    else
        static assert(!upstreamSafe,
            "Upstream owner-result construction is safe: remove/requalify the local bridges");
    enum verify=true;
}
static assert(verify!float);
static assert(verify!uint);
