# Find an original and locate a crop

This develop addition compares copies of the same image after aspect-preserving
resize, moderate sharpening/JPEG and cropping. It returns geometric evidence,
and can abstain. It does not search for semantically similar photographs or
prove which file existed first. Rotation, anisotropic resize and perspective
are outside the first verified model.

Use direct imports `imagery.matching.features`, `.sift` and `.pair`. Install a
C++ compiler, pkg-config and OpenCV 4.x development headers/shared libraries,
version 4.6 or newer (for example
`libopencv-dev` on Debian/Ubuntu). In the application's DUB recipe, select
`subConfiguration "imagery-d" "opencv"`. This configuration takes supplied
pixels; it does not enable imagery's I/O convenience layer. Default/no-io
configurations retain descriptor import and matching without native dependencies;
calling SIFT there returns `backendUnavailable` for an otherwise valid request.
Only the opt-in configuration builds the small C++ bridge; it downloads nothing.

The following complete program creates a grayscale original and a cropped query.
An application normally obtains these raster-d owners from decoding. The small
fixture helper below is only setup; all extraction and matching calls are safe
public UFCS. There is no assumed RGB/alpha interpretation.

```d
import imagery.matching.features;
import imagery.matching.sift;
import imagery.matching.pair;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import std.math : abs;

RasterLease!ubyte image(bool cropped) @trusted
{
    const w=cropped?192:320, h=cropped?160:320;
    auto memory=cast(ubyte*)malloc(w*h);
    enforce(memory !is null);
    foreach(y;0..h) foreach(x;0..w)
    {
        const sx=x+(cropped?64:0), sy=y+(cropped?64:0);
        memory[y*w+x]=cast(ubyte)((((sx/12)*2654435761u^(sy/12)*2246822519u)>>17)%192
            +(sx*73+sy*131)%32);
    }
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,w*h,resource)) {free(memory);enforce(false);}
    RasterLease!ubyte result;
    enforce(tryImportOwnedRaster!ubyte(resource,[PlaneByteLayout(0,w,1)],
        Region2D(0,0,w,h),result).ok);
    return result;
}

void main() @safe
{
    LocalFeatures original,query;
    auto limits=MatchLimits(1_000_000,4_000_000,512UL*512);
    SiftParameters parameters=SiftParameters(1024*1024,512);
    SiftWorkspace workspace;
    {
        auto source=image(false);
        auto edited=image(true);
        enforce(source.view().trySiftOwned(Region2D(0,0,320,320),parameters,
            limits,workspace,original).hasValue);
        enforce(edited.view().trySiftOwned(Region2D(0,0,192,160),parameters,
            limits,workspace,query).hasValue);
    } // pixel owners are released; both descriptor snapshots remain usable
    PairEvidence evidence;
    enforce(query.tryMatchLocalFeatures(original,PairParameters.init,limits,evidence).hasValue);
    enforce(evidence.outcome==PairOutcome.matched);
    enforce(abs(evidence.scale-1)<.01 && abs(evidence.translationX-64)<1);
    enforce(abs(evidence.translationY-64)<1 && evidence.inlierCount>=8);
}
```

Check each status before using its ref output. Failure leaves the previous output
unchanged. A successful `insufficientEvidence` or `noMatch` is an ordinary
recognition result. A catalog consumer scans cached original snapshots, ranks
verified candidates by measured inliers/residuals, and reports multiple verified
original IDs as ambiguous. Identical originals cannot be distinguished visually.
No global hash cutoff is needed. Persistent catalog IDs, checksums and indexes
remain application responsibilities.

Keypoints use full-source (x,y) integer-center coordinates, sigma in pixels and
clockwise radians. Extracted ROIs have independent octave phase/border handling;
top-N features are not partition invariant. Query-to-original evidence obeys
`original = scale*query + translation`. The footprint transforms cell edges at
ROI origin-.5 and origin+size-.5, ordered top-left clockwise. Residuals are in
original pixels; spans are fractions of query ROI dimensions, not probabilities.
Footprints must fit the original within the declared residual tolerance.

SIFT admits one-plane u8 and finite f32 in [0,1], quantized by floor(255*v+.5).
Choose color-to-gray/transfer/alpha policy before calling it. Validity is absent
or a full-source u8 plane with every ROI pixel nonzero; holes are rejected.
Descriptors are 128 nonnegative unit-L2 floats. The exact native-version recipe
must match; imported external descriptors require a deliberate compatible identity.
Keep the source checksum, ROI, native build and extraction cap alongside a cache
entry; the descriptor recipe alone is not the source/cache key.

Copies of `LocalFeatures` and retained immutable slices share GC-managed snapshot
storage; they never borrow pixels or workspace. Slices from a `scope` snapshot
obey that receiver's lifetime. `SiftWorkspace` is reusable and cannot be copied;
use separate workspaces per concurrent caller. Extraction still allocates native
pyramids and immutable results. OpenCV follows its process parallelism policy;
applications configure that before concurrent calls. No library-owned scheduler.

Limits explicitly cover ROI pixels, feature count, D work/result payload and
descriptor comparisons. Native temporary pyramids and allocator overhead are
outside the D byte budgets; pixel limits indirectly bound that work. Cancellation
is checked while gathering and between native/pair stages; a native SIFT call
cannot be interrupted internally. Callbacks run synchronously, and their
exceptions propagate without publication. No @nogc, zero warm allocation,
hard RSS, universal robustness or 60-fps guarantee is made.

The [accepted contract](../adr/0031-local-copy-matching.md) records the finite
calibration/holdout envelope and admission thresholds. The standard defaults
are strict L2 ratio .75 with mutual checks, eight distinct inliers, 256 seeded
trials and three-original-pixel residuals. Use stricter application policies
where false recognition is costly; these are evidence thresholds, not a
calibrated confidence percentage.
