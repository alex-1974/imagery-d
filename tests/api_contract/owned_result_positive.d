// Compile with DIP1000 and safety-deprecation rejection. Consumers can unpack
// and retain a raster result using only the advertised @safe interface.
module owned_result_positive;
import imagery : Levels, tryLevelsOwned;
import imagery.compositing.source_over : AlphaAssociation, BlendMode,
    tryRgbaSourceOverOwned, tryRgbaSourceOverOwnedMode,
    tryRgbaSourceOverOwnedValidity;
import raster : RasterView, Region2D;

@safe bool inspectOwnedResult(scope RasterView!ubyte source)
{
    bool[1] affected = [true];
    auto result = tryLevelsOwned!ubyte(source, Region2D(0, 0, 1, 1),
        affected[], Levels(0, 1, 1, 0, 1), float.sizeof);
    if (!result.hasValue) return false;
    auto owner = result.value();
    auto retained = owner;
    scope auto view = retained.view();
    return view.width == 1 && view.height == 1;
}

@safe void inspectOwnedCompositing(scope RasterView!ubyte source,
    scope RasterView!ubyte destination, scope RasterView!ubyte validity)
{
    const roi = Region2D(0, 0, 1, 1);
    auto normal = tryRgbaSourceOverOwned(source, destination, roi,
        AlphaAssociation.straight, 4);
    auto blended = tryRgbaSourceOverOwnedMode(source, destination, roi,
        AlphaAssociation.straight, BlendMode.multiply, 4);
    auto masked = tryRgbaSourceOverOwnedValidity(source, destination,
        validity, validity, roi, AlphaAssociation.straight, BlendMode.normal, 4);
}
