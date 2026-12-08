module imagery.review_pack_negative;
import imagery.result : rasterSuccess;
import raster.backing : RasterLease;
enum E : ubyte { bad }
static assert(!__traits(compiles,rasterSuccess!E(17)));
static assert(!__traits(compiles,rasterSuccess!string(RasterLease!uint.init)));
static assert(!__traits(compiles,rasterSuccess!E(RasterLease!int.init)));
struct FakeOwner {uint* ptr; this(this) @safe nothrow @nogc {} ~this() @safe nothrow @nogc {}}
static assert(!__traits(compiles,rasterSuccess!E(FakeOwner.init)));
