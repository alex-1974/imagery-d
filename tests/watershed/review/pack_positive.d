module imagery.review_pack;
import imagery.result : rasterSuccess;
import raster.backing : RasterLease;
import std.algorithm.mutation : move;
enum E : ushort { bad }
@safe nothrow @nogc void qualify(RasterLease!uint source) {
    auto copy=source;
    auto moved=move(copy);
    auto result=rasterSuccess!E(moved);
    auto extracted=result.value();
    auto retained=extracted;
}
alias actuallyInstantiate=qualify;
