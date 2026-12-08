# Retained reader coverage evidence

The [reading copy](../reader-coverage-2026-12-08.md) maps all twenty explicitly
named Tier 1/2 families to the independent six-question reviews. It also links
the retained older-family, owned-operation, mask, color, contour and watershed
reviews. No concrete family coverage gap remains in that current surface.

`original-report.md` preserves the reader's report verbatim; absolute paths in
that historical record identify its actual inputs. `input-manifest.json`
preserves their original hashes. The `pages/` extracts are the twelve rendered
pages actually read in the final supplement. Build/run logs and
`consumer-results.json` preserve its original two compiler runs.
`retained-sha256.json` hashes the imported evidence before this explanatory
file was added; it is not a manifest of future generated outputs.

The independently written consumer is retained unchanged at
`tests/documentation_review/coverage/source/app.d` (SHA-256
`32c51610b68b8e2918883ea5aa3151a2f5617cca98dfd1195daa2bc2286d9e74`).
Only its package recipe was adapted to a repository-relative dependency:

```sh
dub run --root=tests/documentation_review/coverage --compiler=dmd-2.111.0 --build=debug --force
dub run --root=tests/documentation_review/coverage --compiler=ldc-1.43.0 --build=debug --force
```

Both adapted runs also pass at the integration base `f424123f500d2c755736466a98a24f9af1fadaa9`.
The ongoing floor CI runs this assertion-enabled consumer too. This is a
qualitative family review by separately commissioned AI readers under the same
operator, not an individual reread of every declaration, a numerical oracle,
human or organizational approval, or a future 1.0 freeze/release approval.
The historical 0.x release waiver remains a historical release record.
