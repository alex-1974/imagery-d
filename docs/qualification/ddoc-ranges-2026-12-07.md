# Ddoc example range reduction — 2026-12-07

Workspace TC-0023, discovered during unfamiliar-reader review #220. All six
supported compilers return the next token location as the unittest endpoint.
DDox 0.16.24 reads inclusive source lines and takes the last closing brace, so a
following one-line function can leak into an example. This affected the rendered
opening and scalar-SLIC examples; native Ddoc output remains correct.

| Compiler | Frontend | Minimal JSON endpoint | Actual closing brace |
| --- | --- | --- | --- |
| DMD 2.111.0 | 2.111.0 | 11:1 | 8:1 |
| DMD 2.112.1 | 2.112.1 | 11:1 | 8:1 |
| DMD 2.113.0 | 2.113.0 | 11:1 | 8:1 |
| LDC 1.41.0 | 2.111.0 | 11:1 | 8:1 |
| LDC 1.42.0 | 2.112.1 | 11:1 | 8:1 |
| LDC 1.43.0 | 2.113.0 | 11:1 | 8:1 |

Both `-unittest` and `-Df` modes agree; commands succeed. Reproduce in a temporary
directory from the repository root, substituting each explicit compiler:

```sh
scratch=$(mktemp -d)
dmd-2.111.0 -c -o- -Xf="$scratch/repro.json" -unittest tests/ddoc_ranges/repro.d
dmd-2.111.0 -c -o- -Xf="$scratch/scope.json" -Df="$scratch/scope.html" tests/ddoc_ranges/scope.d
```

[Retained matrix](ddoc-range-matrix-2026-12-07.json) includes ordinary-function
controls, documented/undocumented module and aggregate unittests, block invariants
and EOF. Ordinary functions have correct endpoints. The recorded error denotes
the following token start, not generally the following function end. The minimal
fixture is 11 lines with the actual test close on line 8.

The independently tasked review traced `parseUnitTest`: it consumes the block
and passes `token.loc` after advancing. The [endloc contract](https://dlang.org/library/dmd/func/func_declaration.endloc.html)
specifies the closing curly bracket; [documented unittests](https://dlang.org/spec/unittest.html#documented-unittests)
are intended to show the test body. No upstream report or fix is claimed.

The workaround preserves raw.json and all declaration content. Before DDox,
`tools/normalize-ddoc-unittests.py` validates each documented generated unittest's
source line/character anchor, matches lexical braces and corrects only the
endpoint in derived docs.json. Strings/characters/raw strings and nested comments
are handled; unsupported quoted token strings, stale anchors and unbalanced
source fail closed. Because DDox ignores endchar, any non-whitespace after the
closing brace also fails instead of publishing same-line trailing source.

Eight extraction regressions include the real next-declaration shape, comments,
literals, stale anchors and same-line leakage. The rendered audit independently
rejects unbalanced example braces. The current source needs 111 endpoint
corrections, including otherwise harmless next-line/aggregate/EOF differences.
Newer compilers with correct endpoints require no correction; keep the canary
and rendered regressions before removing the normalization. This is a bounded
repository-documentation adapter, not a generic D parser or source-API change.
