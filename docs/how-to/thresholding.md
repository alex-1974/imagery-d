# Classify measurements and estimate thresholds

This is a develop addition after v0.5.0. Import `imagery.threshold` directly.
The operators accept u8/u16/f32/f64 raster-d views, including planar, interleaved,
padded and negative-stride sources. No Engine, CRS, product metadata or codec is
required. The first argument is the source (or supplied histogram), so the
ordinary and UFCS forms have the same contracts.

| Task | Entry point |
| --- | --- |
| Fixed cutoff or interval | `source.tryThresholdOwned(...)` |
| Estimate one global cutoff | `source.tryEstimateOtsu(...)` |
| Estimate from supplied counts | `counts.tryEstimateOtsu(lower, upper)` |
| Local mean/Gaussian/Sauvola classification | `source.tryAdaptiveThresholdOwned(...)` |
| Inspect/reuse local cutoff values | `source.tryAdaptiveThresholdFieldOwned(...)` |
| Reuse bounded working storage | Overload taking `ref ThresholdWorkspace` |

## Choose the measurement and masks

`ImageSampleDomain` is defined in `imagery.raster_ops`, and `FilterBorder` in
`imagery.convolution`; import those symbols when customizing the policies.

`ThresholdInput.init` reads raw plane zero. Select another plane explicitly,
or choose `ImageSampleDomain.normalized` to divide unsigned values by their
maximum and require floating values in [0,1]. Luminance modes declare three
distinct RGB indices: `linearLuminance` uses normalized straight linear RGB;
`srgbLuminance` decodes normalized straight sRGB first. color-d supplies transfer
conversion and XYZ-D65 Y. Unsigned components divide by their maximum, floating
components must be finite [0,1]. Alpha does not weight this luminance; convert
premultiplied input before using it. Other source channels are not modified.

Each mask has one full-source byte plane:

| Mask | Meaning |
| --- | --- |
| `estimation` | Any nonzero value includes one unweighted observation in global/local estimation; zero omits it |
| `application` | Binary 0/255 membership: where to classify or publish a local field |
| `validity` | Input availability, nonzero available and zero unavailable |

Estimation membership does not limit where the resulting threshold can be
applied. Binary application is deliberate: fractional editing coverage would
produce a gray mask and is rejected as `invalidMask` within the output ROI.
An absent mask permits all observations/applications. Selection, input validity,
classification validity and opacity are separate concepts.

`ThresholdMissing.exclude` omits unavailable, nonfinite or domain-invalid
observations. `reject` returns `invalidSample` if an active operation needs one.
Omitted estimation membership is not a missing dependency under either policy.

## Interpret the owned output

`tryThresholdOwned` and `tryAdaptiveThresholdOwned` return one independently
owned **two-plane byte raster**, addressed by `ThresholdPlane`:

- `value`: 255 foreground, 0 background.
- `validity`: 255 for a classified observation, 0 for an excluded application,
  unavailable center or empty usable support.

Valid background is therefore `(0,255)` and an unclassified observation is
`(0,0)`. Inverting a predicate never turns missing data into foreground. Only the
value plane should be passed as the binary input of connected components; the
validity plane preserves why some locations were not classified.

`tryAdaptiveThresholdFieldOwned` returns a two-plane double raster: local
threshold and 0/1 validity. Invalid/unrequested field cells store `(0,0)`.
A field needs usable neighborhood support but does not require its center to
be available. This lets callers inspect local estimates independently of center
classification. A computed numeric overflow still fails the whole operation.

All output coordinates start at zero and correspond to the supplied source-
relative ROI. The source remains borrowed and unchanged; new output cannot
alias it. Keep source/mask backing stable for the synchronous call.

## Fixed predicates and Otsu

The four comparisons are explicitly `greater`, `greaterEqual`, `less` and
`lessEqual`, using `lower`. `inside` and `outside` additionally use a finite
`upper >= lower` and independent `includeLower`/`includeUpper` flags. Defaults
are strict greater than zero and closed interval endpoints. Only valid
observations are inverted by `outside`.

Otsu counts a fixed estimation ROI independently of later application ROIs.
Choose 2..65536 uniform bins, including for integer inputs; there is no implicit
integer-only histogram substitution. Limits are observed eligible extrema or an
explicit finite `lower < upper`. Finite outliers of an explicit interval are
rejected, excluded or clamped according to `OtsuOutside`.

Bins use convex binary64-interpolated edges, left-closed/right-open, with the
upper endpoint in the last bin. Rounded coincident edges create empty bins;
boundaries belong to the right-hand bin. The lowest split wins on mathematically
equal between-class scores. A floating score filter falls back to bounded exact
integer cross-products near ties, including large counts, without hidden BigInt
allocation. The returned threshold is the winning **bin center**. It is quantized
and need not separate every original observation within that bin.

A constant eligible source returns its sole value, `bins=0` and
`degenerate=true`, without histogram allocation. Explicitly clamped constants
return the clamped value. One occupied nonconstant bin returns its center as a
degenerate estimate. Empty estimation returns `invalidSample`. Supplied counts
must sum to at most `ulong.max`; overflow returns `invalidParameter`. A supplied
histogram cannot recover the original constant inside its occupied bin.

Use a common fixed estimation domain when applying one global threshold to
multiple tiles. Re-estimating Otsu independently on every tile changes its
statistical question and may change its threshold.

## Adaptive windows and numerical units

Set `AdaptiveThresholdOptions.method` to mean, Gaussian or Sauvola. Radius 0..128
defines a square side `2*radius+1`. Gaussian sigma is explicitly positive and at
most 32 source pixels; support is the selected radius, without an implicit
Pillow/OpenCV approximation. The formulas are:

```text
mean/Gaussian: T = localMean - offset
Sauvola:       T = localMean * (1 + k*(populationDeviation/R - 1)) - offset
```

Offset and Sauvola `dynamicRange` (R) use the chosen measurement units; R must
be explicitly finite and positive for Sauvola. Its k is finite and nonnegative.
No fixed unsigned/float R is guessed. Changing the measurement scale requires
scaling offset/R accordingly. Choose one of the four single-bound comparisons
for the binary decision.

Source-view borders reuse `FilterBorder`: replicate, repeated-edge reflect,
whole-sample mirror, wrap or scalar constant. The scalar constant is in the
working measurement units, including normalized Y for luminance. Borders apply
at complete view edges, not ROI boundaries. Constant-border observations are
available values; physical estimation/validity masks apply to mapped source
locations. Zero Gaussian coefficients create no dependencies. Missing exclusion
renormalizes count/mass; empty support is invalid, rather than a zero-valued
observation.

Local means and population variance use centered/scaled double carriers and the
shared `WindowMoments`; Gaussian coefficients reuse the shared sampled helper.
They avoid narrowing scientific measurements to Float32 and avoid squaring huge
raw measurements. Constant supports preserve their mean exactly. Finite
intermediate/output overflow, for example a nonrepresentable Sauvola ratio or
cutoff, returns `invalidSample`. No full-domain absolute-error promise is implied.
Different external reduction orders can differ near classification boundaries.

Dense eligible mean/Sauvola requests reuse source-anchored statistics tiles;
Gaussian and wider/masked carriers use bounded row/ring reductions. The choice
and arithmetic depend on the complete source/policy, independently of ROI origins. With the same complete source view and policies, ROI/stripe
partitions
produce exact corresponding crops. A physically cropped source view defines new
borders and is a different request.

## From image measurements to connected components

This complete program uses supplied decoded pixels. A decoder-owned raster can
be used in the same calls; keep each owner alive while its view is borrowed.
Check Results before extracting owners for the next operation.

```d
import imagery.threshold;
import imagery.raster_ops : ImageOperationLimits, ImageSampleDomain;
import imagery.convolution : FilterBorder;
import raster : RasterLease,Region2D;
void main()
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(7);enforce(memory !is null);memory[0..7]=[cast(ubyte)0,255,255,0,255,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,7,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,7,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,7,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    auto limits=ImageOperationLimits(4096,65536);
    import imagery.analysis.primitives : tryConnectedComponents;
    OtsuOptions histogram;histogram.bins=2;
    auto estimate=input.view.tryEstimateOtsu(roi,ThresholdInput.init,histogram,limits);
    enforce(estimate.hasValue);
    auto result=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate(ThresholdComparison.greater,estimate.value().threshold),limits);
    enforce(result.hasValue);auto mask=result.value();
    auto binary=new ubyte[7];foreach(x;0..7)enforce(mask.view.trySample(ThresholdPlane.value,x,0,binary[x]));
    auto labels=new uint[7];auto components=binary[].tryConnectedComponents(7,1,labels);
    enforce(components.hasValue&&components.value()==2);
}
```

## Working memory, cancellation and failures

`ThresholdWorkspace.init` is empty reusable scratch. It cannot be copied or
used by two active calls. Histogram counts, source rows, coefficients and a
window-height moment ring are retained, with at most 256 output columns per
stripe. Dense eligible mean/Sauvola requests additionally admit statistics tiles
of at most 256x256 source pixels, expanded by their window halo. A small output
ROI can still admit a complete source-anchored tile. This bounded staging can
cover a small source, but never grows into an unbounded full-frame intermediate.
No source/callback is retained. The mean-only row fallback avoids variance work;
the shared dense kernel also computes moments for its numerical guards and
rebasing. Sauvola reuses the established moment carrier.

`maxWorkBytes` admits all retained capacity plus conservative old/new replacement
overlap, including buffers left after a smaller or different request. One-shot
calls use private scratch. Fixed predicates use no algorithm heap scratch;
constant one-shot Otsu also needs none. `maxResultBytes` admits the complete new
two-plane pixel payload; plain Otsu values have no pixel output. Zero caps are
real zero limits. Scalar stack/metadata, input, allocator/GC overhead, discarded
blocks awaiting collection and unrelated owners are excluded: this is not RSS
or exact retained-subscriber accounting.

A returned failure publishes no partial owner/estimate and leaves the source
unchanged. Working storage may change. Allocation Errors and exceptions from
cancellation queries propagate. Queries occur per scan/gather/output row, during
histogram splitting and before publication; one long row/tap loop has no real-time
interruption bound. No universal no-throw/rollback or new frame-rate claim is made.

See [ADR 0034](../adr/0034-threshold-masks-and-estimation.md) and
[qualification](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/threshold-2026-12-07.md)
for independent controls, accuracy and measured costs.
