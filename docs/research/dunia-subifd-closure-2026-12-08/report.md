# Scoped independent F1 closure

**F1 is closed for the exact provider, source and executable identified below.** No additional actionable finding arose in this scoped check. The original final review, novel results and fixtures remain unchanged. This supersedes only the open status of F1 in that earlier report.

## Exact identity check

- Dunia source: `a0e7766c361b827f50c1d65ea5d9f42d763f8614`.
- Earlier reviewed Dunia source: `a11e795d252733aee7c143fc78fb281bc2eaadef`.
- Provider: `9ba87c56fee4e2a0a16e4a205dea520e9c000032`.
- Frozen executable: `/home/alexander/Dokumente/ChatGPT/dunia-image-pipeline/.qualification/subifd-final/candidate/preview`.
- Executable SHA-256: `ee8e9ac770fc22c1ad484fa5ac1b8c222a978ed0205d68af700cb8ac1e8c6872`.

Dunia was frozen using `git archive` of the exact source commit into `frozen/`, with archive retained as `dunia.tar`. All three frozen preview source files match the live committed source. `identities.json` records their hashes and verifies the executable hash is unchanged after the checks. The provider vendor marker matches the specified commit and all 248 regular files in an independently generated archive of that provider match the vendor snapshot. No executable build was run in the Dunia checkout or against its supplied executable.

## Raw provider metadata check

The small provider diff adds public technical `hasSubIfds` and `subIfdCount` facts to `TiffImageInfo`. Both classic and BigTIFF parser switches set presence on occurrence, even if count/type are zero, and retain the first raw count. They do not read child offsets, validate types, traverse children or admit overview support. Public comments reflect those limits.

An independently built public consumer passes 32 metadata fixtures under each of DMD 2.111.0 and LDC 1.43.0, checked-optimized. Fixtures cover both container forms and byte orders, absence, count zero, self/unbacked offsets, duplicate ordering, invalid type, and maximal raw counts. Inspection/planning/decoded-source metadata agree and base pixels remain unchanged. This was a targeted public sample, not the broad native/metadata matrix. Source, fixtures, logs and results are retained in `provider-review/`; its report records a corrected preliminary fixture-encoder failure honestly.

The same public consumer additionally inspects all seven closure fixture variants. `metadata-results.json` confirms the absent and NextIFD-only controls have false/zero; real/self/combined SubIFD controls have true/one; zero-count and zero-count/type-zero controls have true/zero. These facts propagate through inspection, planning and decoded-source metadata. The provider still decodes the base pixels without traversing child IFDs; the application owns the profile rejection.

## Frozen Dunia source check

At `preview/source/preview.d:182`, a conditional compilation branch rejects `info.hasSubIfds` before native materialization. The existing NextIFD-zero check remains. The restriction applies in `readOwned`, shared by RGB, NIR and validity reads.

For providers lacking the public presence fact, a second conditional branch after an otherwise-successful decode unconditionally fails before materialization/publication. This preserves the older released RGB decoder failure diagnostic while preventing an older provider that decodes successfully from establishing an unknown one-IFD profile. That fallback was source-reviewed here; I did not rebuild or run an old-provider executable.

The application reuses provider facts and adds no second TIFF parser. The preview guide now explicitly documents rejection of any SubIFD occurrence, including zero count/malformed presence, and fail-closed behavior for providers lacking that fact. The permanent five-control regression includes the independently isolated NextIFD-only fixture, with tag 330 retagged to unknown 65000. I inspected that regression but did not duplicate its author matrix.

## Original F1 and admission controls

Eight runs against the frozen executable pass:

| Check | Expected and observed result |
| --- | --- |
| Absent-tag positive | Exit 0; complete/fine receipt; exact constant RGB float32, scalar NIR/red and translated-ROI oracle pass |
| Original valid real SubIFD overview | Exit 1; explicit Embedded SubIFDs diagnostic; no fresh output |
| Original self-referential SubIFD | Exit 1; explicit Embedded SubIFDs diagnostic; no fresh output |
| Present tag 330 with count zero | Exit 1; explicit Embedded SubIFDs diagnostic; no fresh output |
| Present tag 330 with count zero/type zero | Exit 1; explicit Embedded SubIFDs diagnostic; no fresh output |
| Original combined NextIFD plus SubIFD | Exit 1; explicit Embedded SubIFDs diagnostic; no fresh output |
| NextIFD only, tag 330 retagged 65000 | Exit 1; existing profile guard diagnostic; no fresh output |
| Original real SubIFD with prior exports seeded | Exit 1; all prior export files byte-identical |

Every rejected fine-stage input may complete the coarse in-memory stage, but none publishes fine or exports a fresh file bundle. `results.json` and `cases/*.stdout`/`*.stderr` retain all outputs. The original real/self/combined-NextIFD fixtures are copied byte-for-byte; the new zero-count and isolated NextIFD controls are simple recorded byte patches in `check.py`.

## Original evidence preservation check

Hashes of the original report, findings, novel source/results, reader replay results, and all original novel TIFFs are unchanged after this closure. Their before/after values are retained in `identities.json`. No original record was rewritten to turn its earlier failures into passes. All closure files were written to this fresh directory; provider review material was copied in for self-contained retention.

## Scope and limits

This closes the demonstrated SubIFD admission hole for these exact identities. It is not broad decoder, release, ownership, performance, malformed-input/fuzz, GUI, viewport/cache, or manual scene acceptance. I did not repeat the seven-cell Dunia matrix, full 26-case reader replay, full provider matrix or DDox. Their passes were supplied by the coordinator, not independently rerun here. No hosted-check, push or publication state was queried.

No source edits, commits, pushes, merges, issue/register writes, releases or publication were performed. The source checkout was clean at the frozen commit during the checks. Provider preparation remains separate from publication.

## Reproduction and retained material

```sh
python3 /tmp/dunia-f1-closure-a0e7766/check.py
```

The script requires a fresh `cases/` output set because the seeded prior-export directory must not already exist. Move/preserve the earlier outputs before replaying. It uses only the maintainer-confirmed frozen executable and exact copies of the original F1 fixtures. The 40-second per-invocation timeout and disabled core dumps keep the check bounded.

- `check.py`, `check.log`, `results.json`: scoped closure source and results.
- `frozen/`, `dunia.tar`, `identities.json`: exact committed source and executable/fixture identities.
- `cases/`: retained inputs, adapted manifests, stdout/stderr and successful/prior export records.
- `metadata-requests.json`, `metadata-results.json`, `metadata.stderr`, `provider-verification.json`: raw facts on the actual closure fixtures and exact provider snapshot comparison.
- `provider-review/`: exact provider archive/diff, independently authored consumer and fixture generator, expected values, build/run logs, metadata results, tool versions and preliminary-harness correction record.
- `closure.json`: compact F1 disposition for the coordinator.
- `sha256.json`: retained review file hashes.
