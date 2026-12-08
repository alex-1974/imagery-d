# Retained SRgba8 accounting: adapt the closed protocol, defer production

Research #74 is answered with **ADAPT** for a closed serial producer/delivery
protocol and **DEFER** for production admission and general raw-lease exact
residency. No raster-d API extension is justified by this proof. No production
API, scheduler, backing implementation or public foreign reference counter is
introduced, and historical PR #73 remains closed and unmerged.

The experiment uses the public raster-d **0.5.5** malloc-adoption/import APIs
and real color-d **0.4.0** `SRgba8` pixels. The historical 0.2-generation proof
is retained as history, not represented as a current compiler qualification.
The examined production public API has no custom release-callback import;
`package(raster)` mechanisms are not used by the consumer.

## Compared contracts

| Delivery contract | Defensible accounting | Decision |
| --- | --- | --- |
| A: closed handles, fresh size-bound producer, no raw owner export | Union of controlled cache, delivered and active-borrow charges; refund after their actual lease drops | Adapt as research mechanism; production deferred |
| B: unrestricted raw RasterLease output | Conservatively retain the charge until a separately defined epoch/session ends; no observed last foreign release | Valid upper-bound policy, with capacity stranded until the chosen end point; not exact residency |
| C: unrestricted raw output with exact last-release refund | Needs a genuine lifecycle contract not supplied by the released public API; count snapshots cannot provide it | Defer; no new generic need established by the current bounded consumer |

B and C are contract analyses plus executable counterexamples, not new
production implementations. There is no evidence that the actual consumer
must export freely copied raw leases. A supports two independent long-lived
subscribers and complete frame access; a synchronous sample-only API has not
been substituted for that requirement.

## What is actually proved

The [generation fixture](../../tests/retained_accounting/generation/app.d)
creates fresh 4×4, 64-byte packed payloads. Producer ownership is moved into
the cache before delivery. A/B/C reuse the same cache slot with distinct
generation IDs; two A subscribers survive eviction, independently close, and
continue reading unchanged full frames. Handles also survive cache-object
destruction and GC without a deliberate audit reference. Move, explicit retain,
double close, stale IDs, metadata exhaustion, exact budget rejection,
pre-allocation cancellation, post-import cancellation and late unsubscribe
have explicit checks. A C linker witness forwards actual libc `free` and
counts ten tagged pixel releases; it is test instrumentation, not a fictional
public callback. Physical release means return to libc, not RSS reduction.

A discovered reentrancy defect was fixed within the experiment: `withView`
holds an actual temporary RasterLease and an accounting borrower. Its exit
first drops that lease, then removes borrower participation and possibly
refunds. Closing the final delivery inside a callback cannot free or refund
pixels still being read. Independent nested-borrow, exception-unwind and
same-handle/new-generation cases confirm this ordering. The accounting record
counts known protocol participation, not raster-d's internal references.

Charge getters explicitly include declared metadata surcharges. Cache,
delivered and borrowed charges overlap and must not be added; retained charge
is their union. A separate nonzero-surcharge case reserves 160 = 128 planned
payload peak + 32 declared surcharge; publication retains 80 = 64 pixel bytes
+ 16 surcharge. Actual pixel allocation remains 64 bytes until the last drop.
The 128-byte planned reservation is not a measured compositor peak: this
fixture allocates its packed 64-byte output directly. Metadata GC storage is
separate from that payload cap.

## Reproducible evidence and limitations

- [First independent review](retained-accounting-independent-review-2026-12-07.md)
  establishes actual public APIs, a smaller stack-registry proof and foreign
  alias/empty-geometry counterexamples, with its narrower lifetime boundary.
- [Independent follow-up](retained-accounting-followup-review-2026-12-08.md)
  runs its own snapshot and fixtures: **78/78 expected outcomes** on six
  compilers, debug/release, including a positive borrowed-view control and
  eighteen specifically diagnosed negative forms. Its later targeted
  DMD-floor release run confirms the charge-name/surcharge correction; it does
  not misrepresent that targeted run as a repeat of the earlier matrix.
- [Retained follow-up artifacts](../../tests/retained_accounting/followup/)
  preserve sources, snapshots, commands, hashes, expected setup/intermediate
  failures and final logs, excluding executable/object files. Absolute `/tmp`
  paths in the original report/runner are historical; replace the evidence
  root and local package paths when rerunning that independent pinned recipe.
- The repository [runner](../../tools/verify-retained-accounting.py) passes
  **54/54 expected steps** over DMD 2.111.0/2.112.1/2.113.0 and LDC
  1.41.0/1.42.0/1.43.0, debug/release, with DIP1000 and DUB 1.40.0. It now
  checks the success marker and intended negative diagnostics rather than
  accepting arbitrary compiler failures. The
  [final matrix](../benchmarks/retained-accounting-2026-12-08/diagnostic-final/matrix.json)
  and logs retain this final runner execution. A prior
  [charge-corrected matrix](../benchmarks/retained-accounting-2026-12-08/charged-final/matrix.json)
  is separately retained, not counted again. DMD uses `-de`; LDC leaves an
  unrelated upstream mir-core LLVM-version notice visible while rejecting
  safety deprecations. This is not a globally deprecation-free LDC claim.

```sh
DUB=dub-dlang-baseline python3 tools/verify-retained-accounting.py --output=/tmp/retained-proof
# CI may pass the absolute compiler executable rather than a family selector:
DUB=dub python3 tools/verify-retained-accounting.py --compiler="$DC" --output=/tmp/retained-floor
```

Local release costs are diagnostic, not a performance admission. On the final
six-compiler matrix, medians for raw-copy/read/drop, cache-deliver/read/close,
and explicit-retain/read/close respectively are approximately 37–55/87–110/
60–73 ns for DMD and 3.3–3.6/17–19/15–17 ns for LDC. Each has three warmups,
five timed rounds of 20,000 operations and a checksum. The host was not
isolated, mode order was fixed, and compiler folding remains possible.
`withView` borrower overhead is not separately benchmarked. Observed metadata
GC allocation is 256 bytes; Delivery is 24 bytes, cache 56 bytes; the separate
20,000-acquisition loop observes zero thread-GC allocation. This is neither
zero total allocation nor an all-in memory/RSS bound.

General adoption of arbitrary owners remains unsafe as an exact accounting
claim: independent counterexamples retain a hidden raw owner or admit a fresh
256-byte 8×8 owner under a 64-byte 4×4 plan. The private experiment's
`adoptCompleted` does not enforce provenance/size binding; the controlled
fixture producer does. Production would require an enforced producer boundary,
actual compositor peak/fault-injection qualification, terminal publish/cancel
ordering, relevant container/Result composition and representative cost gates.
Thread safety is not provided. These are explicit deferred production scopes,
not an implied extension of the completed limited research decision.
