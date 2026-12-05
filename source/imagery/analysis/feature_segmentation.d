/++
Turn image masks and Canny edges into connected regions. Use `imageComponents`
for an existing source or `cannyComponents` for the edge-to-component path.
Supply the component storage and validity policy described by
`imagery.analysis.feature_components`.
+/
module imagery.analysis.feature_segmentation;

import imagery.analysis.feature_components : ComponentReader, ComponentSample;
import imagery.analysis.feature_regions : Engine, Feature, Source, Value, Provenance;
import raster.region : Region2D;
import std.algorithm : min;
import std.math : abs, isFinite, PI;

@safe:

private void validateWindow(const Source source, Region2D window, size_t length)
{
    if (window.empty || window.width > 258 || window.height != 1 ||
        length != window.width || window.x > source.width ||
        window.width > source.width - window.x || window.y >= source.height)
        throw new Exception("Invalid component-reader window");
}

/++
 Prepare Canny edges of an image as pieces that can be grouped into connected regions.
 It measures how fast the brightness changes at each pixel (Sobel), thins the changes to lines one pixel wide, and marks each remaining pixel as strong (change at least `high`) or weak (at least `low`). Label the result with eight-connectivity and `requireSeed = true`: a weak pixel then stays an edge only if it is connected to a strong one. That is Canny's hysteresis.
 Returns a reader that delivers the strong and weak edge samples row by row. Throws an `Exception` unless 0 < `low` ≤ `high` and `high` is finite.

 Params:
  source = Pixel provider of the image whose edges are traced. See `Source`.
  low = Weak-edge threshold for the brightness change; greater than 0 and at most `high`.
  high = Strong-edge threshold; at least `low`.

 Throws:
 Exception for Invalid Canny thresholds.
+/
ComponentReader cannyComponents(Source source, double low, double high)
{
    if (!(low > 0 && low <= high) || !isFinite(high))
        throw new Exception("Invalid Canny thresholds");
    auto engine = new Engine;
    return (Region2D window, scope ComponentSample[] samples) {
        validateWindow(source, window, samples.length);
        const left = cast(size_t)(window.x != 0);
        const top = cast(size_t)(window.y != 0);
        const width = left + window.width + (window.x + window.width < source.width ? 1 : 0);
        const height = top + 1 + (window.y + 1 < source.height ? 1 : 0);
        const support = Region2D(window.x - left, window.y - top, width, height);
        Value[260 * 3] gradients;
        engine.run(source, support, Feature.gradient, 32,
            (Region2D tile, scope const(Value)[] values, Provenance origin) {
                foreach (i, value; values)
                    gradients[(tile.y - support.y + i / tile.width) * width +
                        tile.x - support.x + i % tile.width] = value;
            });
        foreach (i, ref sample; samples)
        {
            sample = ComponentSample.init;
            const gx = i + left;
            const value = gradients[top * width + gx];
            sample.valid = value.valid;
            if (!value.valid || !value.orientationValid || value.channels[0] < low)
                continue;
            const angle = (value.channels[1] + PI) % PI;
            const direction = cast(size_t)(angle * 4 / PI + 0.5) % 4;
            immutable int[2][4] axes = [[1, 0], [1, 1], [0, 1], [-1, 1]];
            const axis = axes[direction];
            const compare = (int sign) {
                const x = cast(int)gx + axis[0] * sign;
                const y = cast(int)top + axis[1] * sign;
                if (x < 0 || x >= width || y < 0 || y >= height)
                    return false;
                const neighbor = gradients[y * width + x];
                sample.valid &= neighbor.valid;
                return neighbor.valid && (sign > 0 ? value.channels[0] >= neighbor.channels[0] :
                    value.channels[0] > neighbor.channels[0]);
            };
            const before = compare(-1);
            const after = compare(1);
            if (before && after)
            {
                sample.state = value.channels[0] >= high ?
                    ComponentSample.State.seed : ComponentSample.State.candidate;
                sample.edge = value.channels[0];
            }
        }
    };
}

/++
 Prepare the pixels of an image as candidates for grouping into connected regions.
 Each pixel is either a scalar value or an OKLab color, which describes colors the way people see them. You can mask out pixels and mark seeds from which regions grow. If a finite color-distance limit is set, neighboring pixels with similar colors are merged into one region (single-link merging), optionally only inside a superpixel cell.

 Params:
  source = Pixel provider of the values to group into regions. See `Source`.
  includeStatistics = `true` to add the color, texture and edge measurements of each region.
+/
ComponentReader imageComponents(Source source, bool includeStatistics = false)
{
    auto engine = new Engine;
    return (Region2D window, scope ComponentSample[] samples) {
        validateWindow(source, window, samples.length);
        auto missing = ComponentSample.init;
        missing.valid = false;
        samples[] = missing;
        engine.run(source, window, source.rgb ? Feature.oklab : Feature.luminance, 32,
            (Region2D tile, scope const(Value)[] values, Provenance origin) {
                foreach (i, value; values)
                    if (value.valid)
                    {
                        auto sample = &samples[tile.x - window.x + i];
                        sample.valid = true;
                        sample.state = ComponentSample.State.candidate;
                        sample.color = value.channels;
                    }
            });
        if (!includeStatistics)
            return;
        foreach (feature; [Feature.localStatistics, Feature.gradient])
            engine.run(source, window, feature, 32,
                (Region2D tile, scope const(Value)[] values, Provenance origin) {
                    foreach (i, value; values)
                        if (value.valid)
                        {
                            auto sample = &samples[tile.x - window.x + i];
                            if (feature == Feature.gradient)
                                sample.edge = value.channels[0];
                            else
                                sample.texture = value.channels[1];
                        }
                });
    };
}

/// Adapt scalar image pixels into component candidates.
@safe unittest
{
    import imagery.analysis.feature_regions : Sample;
    Source source;
    source.width=2; source.height=1;
    source.read=(Region2D row,scope Sample[] values) {
        foreach(ref value;values) value=Sample(5,[0,0,0],true);
    };
    auto read=source.imageComponents();
    ComponentSample[2] observations;
    read(Region2D(0,0,2,1),observations[]);
    assert(observations[0].state==ComponentSample.State.candidate);
    assert(observations[0].color[0]==5 && observations[1].valid);
}
