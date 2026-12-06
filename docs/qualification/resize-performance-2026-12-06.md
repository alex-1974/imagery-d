# General resize throughput qualification

2026-12-06; #264, following functional #239 / PR #265. Baseline:
`2a74b27d360f3a78db824c639d00328dee854d36`. Final production implementation:
`9843844428ab25cc7cd26135fc5337673f304e5a`. These are develop changes after
v0.5.0, with no release, ISA-floor, frame-rate or RSS guarantee.

## Mechanism and preserved contracts

The old vertical loop resolved ring indices using integer division for every
pixel/component/tap. The portable LDC disassembly of `render!(float,0)` contains
32/64-bit integer division paths inside those loops. The candidate resolves a
slot once per contributing row, then traverses contiguous output pixels.
Strict successful horizontal filtering establishes positive full support, so
one vertical support sum applies to the whole row. Exclusion retains per-pixel
support and availability. Raw numeric double keeps its complete scaled,
constant-preserving accumulator, including extreme finite values.

Horizontal one/three/four-channel paths use consecutive coefficient/data slices
and independent scalar lane accumulators, retaining each component's tap order.
Other numeric channel counts keep a generic path. Equal-length guards expose
bounds proofs to the compiler. No unsafe pointer access, hand-written SIMD,
fast-math, relaxed bounds policy or new `@trusted` block is introduced.

sRGB8 gathering indexes color-d's immutable decoder with the actual byte,
avoiding byte → normalized double → rounded byte. Premultiplication still uses
color-d. Validation omitted in these paths is tautological for their types:
raw unsigned samples are finite, and decoded byte sRGB/alpha is finite [0,1].
Floating domains, other transfer modes, premultiplied-cone checks, masks and
background conversion remain fully validated.

The gathered source-row buffer is reused for a vertical output row only after
all contributing horizontal rows have been gathered. Required double capacity
is the maximum of source-span×channels and target-width×(channels+1). The
existing retained/growth admission accounts for it before allocation; there
is no full-frame intermediate or unbudgeted row allocation. Enlargements can
therefore require a modestly larger admitted workspace. Each new call still
resets ring identity, and output owners remain independent.

No public signature, filter geometry/rounding, color/alpha role, validity,
source stability, callback/cancellation checkpoint or partial-overview-delivery
contract changes. ADR 0032 records the internal refinement.

## Evidence and controls

`tools/compare-resize.py` first checks exact baseline/candidate equality on all
1,027 cases, then runs the independent oracle and ordinary consumer for both
fixed binaries. Timing uses four balanced baseline/candidate cycles (AB, BA,
AB, BA). Each prepared batch has three warmups and seven measured rounds;
one-shot has two warmups and five measured rounds. Raw rounds, checksums,
binary SHA-256, source revisions, CPU and affinity are retained in
[the paired record](../benchmarks/resize-performance/paired-2026-12-06.json).

Build: LDC 1.43.0, DUB release/no-io, portable default CPU, no fast-math or
bounds override. Measurements run after compiler/profiling work finishes,
pinned to logical CPU 5 on Intel Core i7-9750H. Frequency/turbo/governor are
not locked. Both source fixtures and JSON/report construction are outside the
operation timer; D admission, owner allocation and output conversion are inside.
The shared fixture uses affine interleaved rows with three padding samples;
source values/types/grids are identical between D binaries.

Pillow 12.3.0 / NumPy 2.4.6 controls alternate before/after D pairs. Scalar
controls use F-mode Lanczos3 AA and the same truncated/normalized borders.
Linear-premultiplied RGBA uses four F planes, an owned stack and final cone
clipping. Pillow's float32 intermediate differs from imagery's double
intermediate. Source preparation is excluded in both; extra Pillow packing
allocations are included and disclosed. Center checksums verify aligned input
units/processing in addition to the broader independent numerical oracle.
No encoded-RGBA timing substitutes for linear-premultiplied work.

## Numerical, ownership and safety gates

Six compilers (DMD 2.111.0/2.112.1/2.113.0, LDC 1.41.0/1.42.0/1.43.0) run
no-io/default root units, strict DIP1000 positive/negative APIs, and external
resize consumers in debug and optimized-with-checks modes. Every optimized
executable runs the existing 1,027-case independent rational/kernel/color
reference. Supported layouts and full/row/pixel target partitions compare
exactly. Consumer coverage now includes numeric, sRGB and linear RGB for every
type/layout, reused upsample scratch for one/two/three/four/five planes,
changed source contents, exact retained-cap admission and unused NaNs at zero
Lanczos taps. The latter must succeed for the selected finite pixel and reject
a full grid that needs an invalid sample.

Actual filtered-source-archive consumers run baseline DMD debug and latest LDC
release. Rendered Ddoc covers 1,430 public declarations, including 80 resize
declarations, without a new export. Package shape/link checks remain enabled.
Raw numeric double, empty-support/exclusion rules, unsigned half-boundary
rounding, transparent hidden RGB, cancellation, retained owners and the
cancellation/grid-mutation admission regression stay in the controls.

## Phase diagnostics

`ImageryResizeProfile` is opt-in. Ordinary binaries contain no phase clocks or
record output. [Baseline instrumentation](../benchmarks/resize-performance/baseline-profile.patch)
changes diagnostics only; `tools/profile-resize.py` can rebuild either archived
revision with the same current benchmark consumer. Retained
[baseline](../benchmarks/resize-performance/phases-baseline-2026-12-06.json) and
[candidate](../benchmarks/resize-performance/phases-candidate-2026-12-06.json)
records distinguish gather/decoding, horizontal filtering, vertical filtering
and sample conversion/stores.

Per-pixel clocks perturb the vertical/write split, especially for enlargement,
and code generation changes with instrumentation. These diagnostic probes may overlap correctness builds and have no CPU pinning.
Phase records locate work;
they are not uninstrumented latency estimates or additive performance claims.
The ordinary balanced release measurements decide promotion.

## Reproduction

Build the baseline from its actual filtered archive, while using the current
benchmark consumer identically for both revisions:

```sh
mkdir -p /tmp/resize-baseline/package /tmp/resize-baseline/consumer/source
git archive 2a74b27d360f3a78db824c639d00328dee854d36 | tar -xf - -C /tmp/resize-baseline/package
cp tests/resize/source/app.d /tmp/resize-baseline/consumer/source/app.d
cat > /tmp/resize-baseline/consumer/dub.sdl <<'DUB'
name "imagery-resize-baseline"
targetType "executable"
dependency "imagery-d" path="../package"
subConfiguration "imagery-d" "no-io"
DUB
dub-dlang-baseline build --root=/tmp/resize-baseline/consumer --compiler=ldc-1.43.0 --build=release
dub-dlang-baseline build --root=tests/resize --compiler=ldc-1.43.0 --build=release
python3 tools/compare-resize.py /tmp/resize-baseline/consumer/imagery-resize-baseline tests/resize/imagery-resize-consumer --candidate-ref 9843844 --cycles 4 --cpu 5 --output /tmp/resize-paired.json
python3 tools/profile-resize.py --ref 2a74b27 --baseline-patch --output /tmp/resize-phases-before.json
python3 tools/profile-resize.py --ref 9843844 --output /tmp/resize-phases-after.json
```

Choose an available CPU on another host; record that change. The existing
`tools/test-compiler-matrix.sh`, `tools/verify-api-probes.sh`,
`tools/verify-resize-reference.py`, `tools/verify-resize-archive.sh` and
`tools/build-docs.sh` reproduce the functional/package gates. Hosted exact-head
PR and subsequent develop push results are recorded in the integrating PR.

## Results and accepted remaining tradeoffs

| Workload, Lanczos3 AA | Baseline prepared ms | Candidate prepared ms | Gain | Candidate one-shot ms | Candidate / Pillow |
| --- | ---: | ---: | ---: | ---: | ---: |
| scalar-f32-down | 38.4584 | 14.1806 | 2.71× | 15.0998 | 3.59× |
| scalar-f32-up | 30.1455 | 9.5645 | 3.15× | 10.0457 | 3.53× |
| numeric-rgba8-down | 109.9492 | 25.8510 | 4.25× | 26.8910 | not compared |
| srgb-rgba8-down | 112.7392 | 32.3056 | 3.49× | 33.3340 | not compared |
| linear-premultiplied-rgba32-down | 98.0925 | 32.3202 | 3.04× | 32.8158 | 1.90× |

The gain is present in every balanced cycle, rather than inferred from one
fast run. One-shot includes setup; prepared calls keep the plan/scratch.
Plan creation remains the existing O(coefficient count) process; raw per-cycle
preparation measurements are retained in the record. No new prepared abstraction
or universal break-even claim is introduced.

The mature F-mode reference still wins the aligned scalar cases by about 3.5×,
and the linear-premultiplied RGBA pipeline by about 1.9×. The implementation
accepts that remaining portable-throughput tradeoff for this refinement:
double intermediate/ordered accumulation, explicit finite/mask/color admission,
a bounded reusable row ring, checked affine source access and full-domain
fallbacks are retained. The source-byte and loop-index redundancies were
removed; measurements do not prove that precision/safety alone explain the
entire remaining ratio. Further speed claims would require separate evidence
and must preserve these controls. This resolves the stated profiling,
optimization and qualification scope of #264, not a promise of Pillow parity.

| Workload | Plan bytes | Baseline scratch bytes | Candidate scratch bytes | Candidate result bytes | Peak active payload bytes* |
| --- | ---: | ---: | ---: | ---: | ---: |
| scalar-f32-down | 174,480 | 113,864 | 113,864 | 196,608 | 484,952 |
| scalar-f32-up | 146,000 | 93,760 | 104,000 | 1,769,472 | 2,019,472 |
| numeric-rgba8-down | 174,480 | 285,920 | 285,920 | 196,608 | 657,008 |
| srgb-rgba8-down | 174,480 | 285,920 | 285,920 | 196,608 | 657,008 |
| linear-premultiplied-rgba32-down | 174,480 | 285,920 | 285,920 | 786,432 | 1,246,832 |

*Maximum of twice-plan construction payload versus live plan + workspace +
new pixels for these fresh shapes. Inputs, metadata, GC/allocator overhead and
unreachable allocations awaiting collection are excluded; this is not RSS.
The scalar enlargement adds 10,240 admitted scratch bytes. Downsample scratch,
plan payload and new pixel payload remain unchanged. Prepared helper loops are
`@nogc`; ordinary result metadata still allocates (50 measured GC bytes per
scalar round, 146 per four-plane round), plus separately malloc-owned pixels.

All 12 root unit cells, 12 external consumer cells, six strict API suites and
six full independent reference suites passed on the final production source.
Both actual archive consumers passed; an additional optional x86-64-v3 LDC
archive run preserves exact partitions and the same controls without changing
the default CPU floor. Ddoc/package gates passed. Exact baseline/candidate
comparison covers 44,011 sample outputs and 80 expected error cases. Independent
maximum double error remains 3.109e-15 and Pillow-F error 1.193e-7; the six
one-quantum integer half-boundary cases are unchanged. No accuracy tolerance
was loosened. The existing failure/lifetime and snapshot-mutation controls pass.
