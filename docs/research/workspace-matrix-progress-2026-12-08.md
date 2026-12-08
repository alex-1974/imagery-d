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
| color-d | [PR #212](https://github.com/alex-1974/color-d/pull/212) repairs dependency-aware direct probes and pins comparison DUB. Integrated as c1c7b0a; hosted public/value probes pass all four supported compilers; diagnostic 2.111 pair has genuine CTFE/purity failures. Actual enabled optimized DMD units expose a separate gamut equality assertion; the independent excess-precision/test-only correction and actual-unit CI follow-up are prepared separately. No all-six success is claimed. |
| error-d | [PR #21](https://github.com/alex-1974/error-d/pull/21) repairs platform executable selection and adds strict fixed-DUB matrix. Four older compilers pass seven checks; DMD 2.113/LDC1.43 fail generic pointer-owner construction/copy, tracked in [#20](https://github.com/alex-1974/error-d/issues/20), TC-0020. These are explicit diagnostic failures, not weakened safety checks. Integrated into the new develop line as a1d439b; main is unchanged. |
| imageio-d | [PR #27](https://github.com/alex-1974/imageio-d/pull/27) prepares 0.1.2 TIFF maintenance. Six local fixed-DUB cells pass units/release/GDAL checks; floor/latest broader codec/ownership/archive/roundtrip and DDox pass. Final-head hosted matrix and broader workflows pass on 526cdf850cbb5ab744e1a3bb857753543004837e. Independent follow-up exposed Predictor2/native-format defects; corrective source plus 91-case native regression now pass all six local compiler cells. Earlier hosted green on 526cdf8 is historical, not acceptance of these descendants. Candidate is not yet a published dependency or deployed Dunia acceptance. |
| euclid-core-d | [PR #11](https://github.com/alex-1974/euclid-core-d/pull/11) integrated as 78ea13e; six fixed-DUB hosted jobs and fast pair pass on f5ec9f501f435b5fdc2a821ce5ed197f0dbd20e9. |
| geo3-d | [PR #30](https://github.com/alex-1974/geo3-d/pull/30) integrated as 53eedf2; six fixed-DUB hosted jobs/lifetime contracts and fast pair pass on 230032553b3be752a16d98c5bdab0687a72771b6. |
| geodesy-d | [PR #146](https://github.com/alex-1974/geodesy-d/pull/146) integrated as ddc2b39; six fixed-DUB hosted compiler/consumer jobs and all applicable PR workflows pass on d1671cf0ab7614387ab3fd8a683dc28c3ce65fe1. PM-G4 research matrix now selects fixed DUB explicitly; its broader numerical/performance scope stays separate. |
| credentials-d | [PR #122](https://github.com/alex-1974/credentials-d/pull/122) reuses the verified DMD distribution for fixed DUB without changing DC. Current-develop local six-version units/consumer/negative receipt passes; cold verified installer and outer-export isolation pass. Final-head hosted acceptance pending. |
| quantities-d | partial compiler pair and active research; add a bounded six-version controlled qualification without editing its dirty active work. |
| transport-d | current develop lacks the controlled CI; published/local harness evidence does not establish a current six-version hosted receipt. |
| georef-d | existing docs CI is not a compiler qualification; define the applicable normal suite and retain actual matrix results. |
| compression-d | current dependency/hotfix and historical fixed-matrix evidence need reconciliation against the accepted revision; preserve active branch and release boundaries. |
| proj-d, concurrency-d, planned components | research/planned status must be established individually before applying production release requirements. Do not call an absent production suite a passing or failing release gate. |

The detailed read-only audit preserves original dirty checkout identities and
exact run/branch/dependency records. Subsequent repairs supplement it; they do
not rewrite its historical observations. Remaining gaps keep #16 open.
