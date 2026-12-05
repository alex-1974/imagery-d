# ADR 0030 — Explicit raster operation boundaries

Date: 2026-12-05. Status: accepted for #238.

A consumer can combine the existing dense, owned-tone and feature interfaces,
but repeatedly has to pack strided planes and reconstruct owned images. The
[contract inventory](../raster-operator-contracts.md) distinguishes the actual
existing representations and error/ownership rules rather than relabeling
all operations as one uniform API.

Admit opt-in `imagery.raster_ops` with two small owned adapters sharing checked
ROI/shape/mask/payload admission and raster-d allocation/import. Gaussian reuses
the existing float primitive and explicitly packs one selected source plane at
a time. Nearest selects typed samples with exact 128-bit integer index arithmetic.
Both publish independent RasterLease outputs through the existing typed Result
helper. A narrowly audited malloc/adoption transition is the only new trusted
boundary; raster-d still owns sample access, layout and storage/lifetime validation.

Channel flags and numerical domain are explicit. Graded editing coverage is not
validity or alpha. Affected float halo samples are finite; normalized float
samples lie in [0,1]. Strict Gaussian rejects unavailable halo observations and
never pretends this is missing-data renormalization. Unaffected planes retain
converted source values; callers leave alpha and auxiliary channels unselected
unless their intended operation says otherwise. Nearest performs no numeric or
color arithmetic, preserving samples and association.

Owned adapters were chosen over a generic callback-kernel registry, mutable
range, new Image owner, implicit Source conversion or operation DAG. These
alternatives would add lifetime/aliasing/error contracts without being needed
for the bounded blur → Levels → resize consumer. Existing destination and
prepared paths retain their supported types, allocation behavior and semantics.
Double remains supported for raw reading/ranges/nearest and existing f64 feature
execution; double Gaussian/tone is explicitly not narrowed into f32.

The [executable guide](../how-to/raster-operators.md) demonstrates layout-neutral
composition without geographic metadata. External controls compare the new
Gaussian to an independent direct 2D formula, compare full-source/cropped ROIs,
exercise exact center selection, masks, invalid/nonfinite values, owner retention,
source independence, budgets, cancellation and callback exceptions. Compile
controls cover strict DIP1000 and reject borrowed output escaping its owner,
unsupported double Gaussian and incorrect mask types. Ddoc/consumer/archive gates
protect the published surface. Measurements report the convenience pipeline's
latency, allocation and active logical payload, not a 60-fps or RSS guarantee.

#239 receives a reusable nearest baseline, not completed filter/thumbnail work.
Other core extensions remain separate; this design neither completes real Dunia
acceptance nor changes the independent 1.0 readability requirement.

## Qualification evidence

The [candidate receipt](https://github.com/alex-1974/imagery-d/blob/d96b467f04df29cfed0bc9de5051563e49f6939d/docs/qualification/raster-operator-contracts-2026-12-05.md)
records twelve unit/API cells, twelve debug/optimized consumer cells, four source
archive checks and the rendered/public documentation gates. The
[raw benchmark](https://github.com/alex-1974/imagery-d/blob/d96b467f04df29cfed0bc9de5051563e49f6939d/docs/benchmarks/raster-ops-2026-12-05.json)
and [reproduction runner](https://github.com/alex-1974/imagery-d/blob/d96b467f04df29cfed0bc9de5051563e49f6939d/tools/benchmark-raster-ops.py)
pin the measured source rather than a moving release label. Repository-only
test/evidence files remain excluded from consumer archives.

The recorded 256×192 four-plane Gaussian → Levels → 128×96 nearest convenience
pipeline has an 8.0048 ms median on the named LDC/CPU host, with 1,004,018 thread-GC
bytes per round and a conservative 2,359,324-byte active pixel/scratch upper bound.
Those payload figures exclude inputs, metadata, unreclaimed GC blocks and
allocator overhead; they are not peak RSS or a portable frame-rate promise.
