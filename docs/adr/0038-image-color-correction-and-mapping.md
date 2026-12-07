# ADR 0038 — Explicit image color correction and LUT application

Accepted for #245, 2026-12-07; extends ADRs 0030, 0032 and 0034.

Admit opt-in imagery.color_ops over caller-supplied u8/u16/f32/f64 raster views.
Color operations declare three distinct straight-RGB channel indices and linear
or sRGB encoding; unsigned color normalizes by its maximum, floating color is
finite [0,1]. Alpha and unrelated channels are copied bit-for-bit. No opacity,
illuminant, sensor calibration or spectral role is inferred.

Color correction applies caller-chosen linear RGB white-balance gains, a linear
channel matrix and offset, then OKLab chroma/hue adjustment through color-d.
Hue rotates the a/b plane; saturation scales it. Exact achromatic input bypasses
undefined hue. Full neutral settings copy unchanged samples after active-domain
validation. Out-of-gamut RGB clips explicitly or rejects; arithmetic overflow
fails. No automatic white-balance estimator or ICC engine is admitted.

Numeric LUT application is distinct: one shared or one per-plane finite table,
declared raw/normalized input/output units, explicit coordinate range,
nearest/linear interpolation and clamp/reject outside policy. Affected flags
select numeric planes, including alpha only when the caller requests it. Other
planes retain their exact storage values. Convex interpolation/coverage uses
scaled sums for raw scientific data, without overflowing avoidable differences.

3D LUTs declare normalized linear or encoded sRGB coordinates, cubic edge size
2..65, RGB triples with red index varying fastest, and trilinear interpolation.
They map the declared working RGB space back to the source encoding. Color edit
coverage mixes original/mapped color in linear light and preserves alpha.

Scalar pseudocolor maps explicit plane/luminance measurements to normalized
straight-sRGB RGBA plus a separate validity plane. Palettes are snapshotted from
finite unit sRGB RGBA and interpolated in linear-premultiplied light. Valid zero
alpha is distinct from missing data. Input scalar roles reuse ThresholdInput;
range clamping/rejection, binary application and missing policy are explicit.

LUT/palette preparation produces immutable copied plans, with separate plan and
construction-payload budgets and failure-preserving ref outputs. No raster owner
is duplicated. Point operations use ImageOperationLimits and fixed scalar work;
result budgets count the new raster pixels. Input/mask backing stays stable,
no partial owner is published on returned failure, and allocation/callback
exceptions propagate. Borrowed plans are retained by immutable storage only.

Qualify neutral/achromatic/periodic hue behavior, channel/alpha/NaN preservation,
LUT cells/endpoints and scalar NoData, independent color/interpolation formulas,
ROI/layout laws, work/result admission, DMD/LDC and lifetime probes, real archives,
executable/rendered UFCS photo/pseudocolor examples and release performance costs.

Numeric outputDomain specifies table-result units. Coverage blends those mapped
storage values with original storage values; it does not globally normalize
unselected/partially retained source samples. Normalized table results must be
unit values before conversion. Plans have private constructors as well as
private immutable fields; consumers cannot inject unvalidated table metadata.
Hue periodicity uses the declared binary64 period 2*double(pi), including exact
neutral copying for an integral cycle represented by that same value.
