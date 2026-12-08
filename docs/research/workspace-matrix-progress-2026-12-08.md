> Dated evidence snapshot of the local canonical adoption register, not a second normative workspace contract. Later PR/CI status must be checked at its exact revision.

# Controlled compiler adoption and evidence

Updated 2026-12-08. Coordination tracker:
[imagery-d #16](https://github.com/alex-1974/imagery-d/issues/16).
The workspace is not a monorepo. Each row describes a repository's own
configuration and qualified revision, not a global release or support floor.

Comparison: DMD 2.111.0/2.112.1/2.113.0, LDC 1.41.0/1.42.0/1.43.0, DUB
1.40.0 on Linux x86-64. Exact executable/version/backend and dependency hashes
matter. Six configured entries are not six passing jobs. Diagnostic jobs may
fail; record them explicitly. Portability may use bundled DUB (TC-0013).

## Qualified earlier adoption

These retained receipts were audited on 2026-12-07; they qualify the listed
revision only. Their latest develop commits require fresh qualification when
those commits need acceptance.

| Repository | Exact earlier fixed-DUB matrix | Observed outcome |
| --- | --- | --- |
| geo-d | [42119303016](https://github.com/alex-1974/geo-d/actions/runs/42119303016), afe05833e706583a58655e0d5be93e90976e5ef1 | six compiler jobs pass |
| raster-d | [40554050921](https://github.com/alex-1974/raster-d/actions/runs/40554050921), 69fee76d8e2ad14c02ad8d4c6720a89ce46979ea | six compiler jobs pass |
| osm-d | [42529847770](https://github.com/alex-1974/osm-d/actions/runs/42529847770), e4df1351e65f457fa3ea731030bb9455c9f19155 | six compiler jobs pass |
| containers-d, spatial-index-d, fuzzy-d | exact receipts in [retained audit](https://github.com/alex-1974/imagery-d/blob/ed24c6a99eba93942659daffb547c8934bb3ce35/docs/research/workspace-compiler-rollout-2026-12-07.txt) | six fixed-DUB jobs pass at their recorded revisions |
| imagery-d | repository six-version harness and per-feature qualification reports | accepted imagery portion of #16; newer feature reports retain their own revisions and default/no-io/API/reference scopes |

## Current repairs and explicit gaps

| Repository | Status and next evidence |
| --- | --- |
| color-d | [PR #212](https://github.com/alex-1974/color-d/pull/212) integrated as c1c7b0a; [#213](https://github.com/alex-1974/color-d/pull/213) as 195cc41. Dependency-aware public/value probes and actually enabled ordinary/optimized unittests pass all four supported compilers. Exact-head fast/canary/perf/manual matrix receipts pass on 540ef4f7a63209857a3a000a0a54982f0000d355. Independent excess-precision investigation justifies test-only bounded comparisons; production arithmetic is unchanged. The diagnostic 2.111 pair retains genuine CTFE/purity failures; no all-six success is claimed. |
| error-d | [PR #21](https://github.com/alex-1974/error-d/pull/21) repairs platform executable selection and adds strict fixed-DUB matrix. Four older compilers pass seven checks; DMD 2.113/LDC1.43 fail generic pointer-owner construction/copy, tracked in [#20](https://github.com/alex-1974/error-d/issues/20), TC-0020. These are explicit diagnostic failures, not weakened safety checks. Integrated into the new develop line as a1d439b; main is unchanged. |
| imageio-d | [PR #28](https://github.com/alex-1974/imageio-d/pull/28) forwards already-published main4cbc5ee (v0.1.1) plus controlled CI into develop600bb54. Production source is identical to that published baseline, excluding the held0.1.2 corrections. All six controlled/two fast PR jobs and existing checks pass on41689d7; both develop-push workflows pass. This completes normal-suite compiler adoption independently of publication. Separately, [PR #27](https://github.com/alex-1974/imageio-d/pull/27) remains prepared/unmerged: source9ba87c5/headcb06501 pass all three hosted workflows, native99plusmetadata20 on all six local compilers, archive runtime and rendered Ddoc. Scoped independent SubIFD closure passes8 application and32 metadata controls per DMD/LDC endpoint. The maintainer explicitly holds0.1.2 publication; main/tag/registry/Pages remain unchanged. |
| euclid-core-d | [PR #11](https://github.com/alex-1974/euclid-core-d/pull/11) integrated as 78ea13e; six fixed-DUB hosted jobs and fast pair pass on f5ec9f501f435b5fdc2a821ce5ed197f0dbd20e9. |
| geo3-d | [PR #30](https://github.com/alex-1974/geo3-d/pull/30) integrated as 53eedf2; six fixed-DUB hosted jobs/lifetime contracts and fast pair pass on 230032553b3be752a16d98c5bdab0687a72771b6. |
| geodesy-d | [PR #146](https://github.com/alex-1974/geodesy-d/pull/146) integrated as ddc2b39; six fixed-DUB hosted compiler/consumer jobs and all applicable PR workflows pass on d1671cf0ab7614387ab3fd8a683dc28c3ce65fe1. PM-G4 research matrix now selects fixed DUB explicitly; its broader numerical/performance scope stays separate. |
| credentials-d | [PR #122](https://github.com/alex-1974/credentials-d/pull/122) integrated as ccbf128 by concurrent work. Verified DMD-distribution DUB installer preserves DC and outer exports. Six local current-develop cells and all14 hosted workflows pass on 7f68935aab68bd41f1736140c2a299c91772b3f4; six release jobs pass. Subsequent independent develop changes are not automatically qualified by that receipt. |
| quantities-d | [PR #60](https://github.com/alex-1974/quantities-d/pull/60) integrated as ad359267708bd256eca41806cc3406733b6f4b52. All six controlled and two fast hosted jobs, existing CI, and both develop-push workflows pass. Head 0b8a599c212458bb7e31d3c030efa55375c10190 retains48 local stage outcomes, actual release-unittest execution, both negative suites and debug/release consumers. No production source changes. |
| transport-d | [PR #6](https://github.com/alex-1974/transport-d/pull/6) integrated as 836781bafed4a9ec27f6ce4f8d880888aee870b5. All six controlled/two fast jobs pass on final head 9a78b798ac9ea3f13f0d98e13b001e605aafc394, as does develop-push CI. Actual two-module contracts and HTTP checks exposed and corrected reset-capacity/explicit-close defects. Independent base-sensitive review covers normal returns and overflow; recoverable allocation Error and physical RSS bounds remain outside contract. |
| georef-d | [PR #3](https://github.com/alex-1974/georef-d/pull/3) integrated as ee6c7d3a44824ca5596f208089293aa8f605c392 on the newly created develop line; default main/protections unchanged. All six controlled/two fast jobs pass on final head e0a381dcb8b9e571e67ba2222cfdecf5147f9360, as does develop-push CI. Actual contracts/examples reveal corrected NaN accumulators/inverses, marker guards and pipeline attributes. Independent Fraction-based 2D and base-sensitivity checks pass; benchmark is smoke, not performance admission. |
| compression-d | External dependency, not an admitted canonical-workspace participant in the retained audit. Remote master188d56c remains unchanged; its existing partial pair/unfixed DUB and separate active hotfix are not six-cell workspace acceptance. Qualify through its own lifecycle/owner if explicitly admitted; preserve active branches and release boundaries. |
| proj-d, concurrency-d, planned components | proj-d develop1e6f5ea explicitly has no admitted production API, so production release-matrix acceptance is N/A. Planned geoio/locationref similarly have no fictitious test suite. External concurrency-d now has a public executor candidate on develop3eb2400 and a fixed-DUB baseline-pair workflow; this is neither absent production work nor a six-version receipt. Its lifecycle/release qualification remains separate from this workspace rollout. |

The detailed read-only audit preserves original dirty checkout identities and
exact run/branch/dependency records. Subsequent repairs supplement it; they do
not rewrite its historical observations. The admitted production participants now have an explicit compiler-comparison
recipe, retained execution evidence and recorded diagnostic exceptions. This
completes the adoption coordination of #16, not a simultaneous qualification of
every latest commit, every platform, or every compiler-specific strict contract.
Known color/error diagnostics remain owner work. External dependencies retain
their separate lifecycle; research/planned components have no invented release
gate. The held0.1.2 native-decoder integration remains separate in imagery#145.
