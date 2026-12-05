/++
Measure local noise and detail in a scalar image region. Call
`tryRegionQuality` with samples in declared units, then check the returned
`Result` before reading the measurements. Choose scene-specific thresholds in
the application.
+/
module imagery.analysis.quality;

import std.algorithm : sort;
import std.math : abs, isFinite, sqrt, PI;

import imagery.result : Result;

@safe:

/++
Why a region could not be measured. Nothing is written to `scratch` before the
first two reasons are found.
+/
enum RegionQualityError : ubyte
{
    /// The width or height is below 3, `w * h` overflows, or the source length is not `w * h`.
    invalidSize,
    /// The scratch array holds fewer than `w * h` elements.
    scratchTooShort,
    /// No 3x3 neighbourhood of the region consists of finite samples only.
    noUsableSamples,
}

/// Noise and detail measurements, independent of geographic scale.
/// `.init` has no samples and is not a successful measurement. A successful
/// measurement may legitimately have zero noise/energy/frequency.
struct RegionQuality
{
    /// Robust sigma from the MAD of a normalized separable second difference.
    /// This assumes locally white Gaussian noise; texture can raise the value.
    double noiseSigma;
    /// Mean squared central gradient, in squared input units per pixel².
    double gradientEnergy;
    /// sqrt(gradientEnergy / populationVariance)/(2*pi), cycles/pixel.
    /// A detail-frequency indicator, not a physical sensor resolution estimate.
    /// A single-frequency sinusoid retains this ratio under blur even though
    /// its contrast and gradient energy decrease.
    double detailFrequency;
    /// Number of complete, finite 3x3 stencils included.
    size_t samples;
}

/// Sample count distinguishes empty state from a measured constant plane.
unittest
{
    RegionQuality result;
    assert(result.samples==0);
    float[25] constant=7;
    double[25] scratch;
    const measured=constant[].tryRegionQuality(5,5,scratch[]);
    assert(measured.hasValue);
    result=measured.value();
    assert(result.samples==9 && result.gradientEnergy==0);
}

/++
 Rate an image region with three numbers: how noisy it is, how strong its brightness changes are (gradient energy) and how fine its detail is (detail frequency).
 Use it to compare image quality in a declared scalar unit; thresholds and scene interpretation belong to the caller. Only complete finite 3x3 stencils are included. Noise sigma has input units, energy has squared input units per pixel squared, and detail frequency has cycles per pixel. Source and working memory must be disjoint. Working memory may be reordered even when the result is not replaced. The operation allocates no storage.

 Params:
  source = Read-only dense float32 scalar plane with exactly w*h samples.
  w = Image width in pixels.
  h = Image height in pixels.
  scratch = Caller-owned double working array of at least w*h elements, disjoint from source; overwritten and reordered.

 Returns:
 The three measurements. `RegionQualityError.invalidSize` for a width or height below 3 or a source of the wrong length; `scratchTooShort` when `scratch` has fewer than `w*h` elements; `noUsableSamples` when no 3x3 neighbourhood is finite.
+/
Result!(RegionQuality, RegionQualityError) tryRegionQuality(
    scope const(float)[] source, size_t w, size_t h,
    scope double[] scratch) nothrow @nogc
{
    alias R=Result!(RegionQuality, RegionQualityError);
    if (w<3 || h<3 || w>size_t.max/h || source.length!=w*h)
        return R.failure(RegionQualityError.invalidSize);
    if (scratch.length<w*h)
        return R.failure(RegionQualityError.scratchTooShort);
    size_t count;
    double mean=0, m2=0, energy=0;
    foreach (y; 1 .. h-1) foreach (x; 1 .. w-1)
    {
        const p=y*w+x;
        bool usable=true;
        double high=0;
        foreach (dy; -1 .. 2) foreach (dx; -1 .. 2)
        {
            const v=source[(y+dy)*w+x+dx];
            usable=usable && isFinite(v);
            high += v*(dx==0?-2:1)*(dy==0?-2:1)/6.0;
        }
        if (!usable) continue;
        scratch[count]=high;
        const delta=source[p]-mean;
        mean+=delta / ++count; m2+=delta*(source[p]-mean);
        const gx=(source[p+1]-cast(double)source[p-1])*0.5;
        const gy=(source[p+w]-cast(double)source[p-w])*0.5;
        energy+=gx*gx+gy*gy;
    }
    if (!count) return R.failure(RegionQualityError.noUsableSamples);
    auto values=scratch[0..count];
    values.sort;
    const middle=count%2?values[count/2]:0.5*values[count/2-1]+0.5*values[count/2];
    foreach (ref v; values) v=abs(v-middle);
    values.sort;
    const mad=count%2?values[count/2]:0.5*values[count/2-1]+0.5*values[count/2];
    const gradient=energy/count;
    return R.success(RegionQuality(mad/0.6744897501960817, gradient,
        m2>0?sqrt(gradient/(m2/count))/(2*PI):0,count));
}

/// Constant planes have zero noise and detail; ramps have analytic energy.
unittest
{
    float[81] input=3;
    double[81] scratch;
    auto flat=input[].tryRegionQuality(9,9,scratch[]);
    assert(flat.hasValue);
    auto result=flat.value();
    assert(result.noiseSigma==0 && result.gradientEnergy==0 && result.detailFrequency==0);
    foreach (i,ref v; input) v=cast(float)(i%9);
    auto ramp=input[].tryRegionQuality(9,9,scratch[]);
    assert(ramp.hasValue);
    result=ramp.value();
    assert(result.gradientEnergy==1 && result.noiseSigma<1e-12);
    const small=input[].tryRegionQuality(2,2,scratch[]);
    assert(small.hasError && small.error()==RegionQualityError.invalidSize);
    const wrongLength=input[0..80].tryRegionQuality(9,9,scratch[]);
    assert(wrongLength.hasError && wrongLength.error()==RegionQualityError.invalidSize);
    const shortScratch=input[].tryRegionQuality(9,9,scratch[0..80]);
    assert(shortScratch.hasError && shortScratch.error()==RegionQualityError.scratchTooShort);
}

unittest
{
    float[81] input;
    foreach(i,ref value;input)value=cast(float)((i*17+i*i*31)%257)/16;
    double[81] scratch;
    const measuredReference=tryRegionQuality(input[],9,9,scratch[]);
    assert(measuredReference.hasValue);
    const reference=measuredReference.value();
    foreach(factor;[1.0/1024,1024.0,-1.0]) {
        float[81] changed;
        foreach(i,value;input)changed[i]=cast(float)(factor*(value+128));
        const measured=tryRegionQuality(changed[],9,9,scratch[]);
        assert(measured.hasValue);
        const result=measured.value();
        assert(abs(result.noiseSigma/abs(factor)-reference.noiseSigma)<1e-12);
        assert(abs(result.gradientEnergy/(factor*factor)-reference.gradientEnergy)<1e-12);
        assert(abs(result.detailFrequency-reference.detailFrequency)<1e-14);
    }
    input[40]=float.nan;
    const withHole=tryRegionQuality(input[],9,9,scratch[]);
    assert(withHole.hasValue && withHole.value().samples==40);
    input[]=float.infinity;
    const none=tryRegionQuality(input[],9,9,scratch[]);
    assert(none.hasError && none.error()==RegionQualityError.noUsableSamples);
}
