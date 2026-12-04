# v0.5.0 technical API audit

The candidate deliberately changes the fallible public surface from v0.4.0.
[ADR 0028](../adr/0028-unified-error-reporting.md) and the
[migration guide](../how-to/migrate-0.5.md) describe that compatibility break.
No v1 source/ABI freeze is claimed.

| Contract | Evidence and scope |
| --- | --- |
| Imports, declarations and rendered pages | The compiler/HTML gate at the feature source audits 1,202 declarations; five implementation modules remain excluded from published HTML. The grouped overview retains 43 public modules, all original descriptions/function links and six namespace jump targets. |
| Error and default state | Result is empty at init; success/failure are distinct from error enum values. Old error success/default sentinels are removed. Provider MosaicTileStatus and borrowed per-pixel predicates retain their separate meanings. |
| Parameters and failure state | Negative/nonfinite parameter and rollback regressions accompany the migration. Invalid primitive inputs preserve output; execution failure can partly write. Setup exceptions and D out-parameter resets remain operation-specific. |
| Calling forms and safety | Strict DMD positive probes, LDC safety-diagnostic rejection and negative DIP1000 controls test the supported named/UFCS calls and lifetime boundaries across six compilers. This does not claim arbitrary instantiations or universal nothrow/nogc/CTFE. |
| Owned outputs | Concrete construction bridges retain backing safely; payload copy/move/destruction and extraction are checked independently. The lifetime test releases original references before reading through the extracted owner. Generic copies of entire owner-Result carriers remain limited by upstream inference. |
| Independent consumers | Ordinary consumers, ROI/channel regressions, materialization/GDAL fixtures and source archives are exercised. Candidate exact-head hosted qualification remains required even when local feature-source evidence passed. |
| Numeric/resource behavior | Existing reference and resource gates rerun on the candidate. Existing performance measurements retain their original revision and host; no new timing result follows from documentation/API changes. |
| Readability | Full source/rendered author coverage and executable examples are available. Independent unfamiliar-reader review #220 is waived for 0.x by REVIEW-POLICY.json, not represented as performed. |

Acceptance requires the exact release PR head to pass the seven workflows in
the plan and the clean twelve-cell published-dependency matrix. Record the
accepted technical API state as an annotated freeze/api-0.5.0 checkpoint only
after inspecting those results. Any later public-contract correction reopens
the audit and receives a new checkpoint; never move the old one.
