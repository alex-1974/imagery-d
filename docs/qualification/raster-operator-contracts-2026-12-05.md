# Raster operator contract qualification

Date: 2026-12-05. Scope: #238, additive to develop base
`43190b1cc21f904a7c800b22a49225b83f8f307a` after v0.5.0.
This is author-run technical qualification, not independent review or Dunia acceptance.

## Admitted contract

The inventory in `docs/raster-operator-contracts.md` records types, channel roles,
working/output forms, ROI/borders, masks, errors and lifetime boundaries for the
existing families and linked extensions. ADR 0030 admits two direct-import owned
raster adapters. Gaussian reuses the established float primitive with source halos;
nearest uses exact integer center selection and preserves all raw typed planes.
The complete Markdown and Ddoc examples compose blur → Levels → nearest without
consumer packing loops, inferred color/NoData or required geographic metadata.

Four types are admitted for nearest; Gaussian/tone deliberately admit u8/u16/f32
without silently narrowing double. Graded editing coverage, binary validity,
alpha and auxiliary planes remain distinct. Scalar/caller-buffer/prepared paths
and v0.5.0 behavior are unchanged. #239's additional interpolation filters,
color filtering, thumbnails and overview generation remain open.

## Checks

| Check | Result |
| --- | --- |
| Full ordinary unit matrix | All six DMD/LDC compilers, default and no-io: 12 cells, 42/41 module unittests |
| Strict API/DIP1000 matrix | Same 12 cells pass, including source-view input, owned returns and rejected output-borrow escapes |
| External operator consumer | Six compilers × debug/optimized-with-assertions: 12 cells pass; checks use enforce and remain active in Release |
| External Release consumer | DMD 2.111.0 and LDC 1.43.0 pass the four-type consumer |
| Filtered source-archive consumer | DMD 2.111.0/LDC 1.43.0, default/no-io: four Release cells pass; staged tree `97776d62b121476964b715702a3575fcc6baf5c0` |
| Rendered Ddoc | DMD 2.113.0: 1,279 public declarations, zero failures; attached UFCS examples on both new function pages and limits type |
| Actual Markdown guide | Compiles/runs with DMD 2.111.0 and LDC 1.43.0 |
| Package and patch | Actual git-archive preflight, Python compilation and git diff --check pass |

The runtime consumer performs 6,080 independent sample comparisons, plus mask,
ROI, failure and ownership controls. Four sample types, gray/RGB/RGBA plane counts
and eight padded planar/interleaved/two-sign layout combinations are exercised.
A direct double-precision 2D Gaussian formula is independent of the production
separable kernel; normalized output comparison admits 2e-6 absolute error and the
composed gamma/nearest path admits 3e-6. Whole-source versus cropped Gaussian
results are compared exactly under the shared float kernel. Nearest compares
small integer rational center references; private large-index controls protect
128-bit overflow avoidance and tie behavior.

Additional controls cover full/zero/graded and spatially varying masks at shifted
ROIs, strict halo validity versus nearest sampled validity, selected nonfinite
samples, unselected NaN preservation, signed zero, raw double infinity/NaN,
zero-radius tiny sigma, invalid shapes/domains/budgets, cancellation after work
has begun, query exceptions, source/output independence and owners surviving
both source and Result release. Compile controls reject double Gaussian and
float validity masks; all published entry points remain @safe. The only new
trusted boundary adopts a fresh malloc allocation; raster-d validates imports.

## Measured bounded convenience workload

`tools/benchmark-raster-ops.py` reproduces the retained JSON receipt in
`docs/benchmarks/raster-ops-2026-12-05.json`. It records the compiler/LLVM/DUB/CPU,
CPU affinity, commands, base identity, 54 source SHA-256 values and raw rounds.

The final LDC 1.43.0 run measures a 256×192 four-plane ubyte source with both
stride signs reversed, Gaussian sigma=1, Levels gamma=2 and nearest to 128×96.
Three warmups precede 21 measured rounds: median 8.0048 ms, min 7.5427 ms,
max 23.3003 ms; measured thread-GC allocation is 1,004,018 bytes/round. The
conservative active pixel/scratch payload upper bound is 2,359,324 bytes.
This sum excludes inputs, metadata, allocator/GC overhead, unreclaimed GC blocks
and other external owners; it is not measured peak RSS. Ambient host activity
and GC can affect timing. No prepared-kernel ratio or universal latency/60-fps
claim follows from this convenience workload.

The benchmark harness's first attempt used D's NaN default for an uninitialized
double checksum and correctly failed JSON encoding. The checksum is now
explicitly zero-initialized, and output values are checked before accumulation;
no failed timing receipt is presented as numerical evidence.

All local checks reuse installed dependencies. Hosted exact-head checks remain
the integration gate. No release, stable Pages publication, retained-subscriber
accounting or independent scene/readability acceptance is claimed.
