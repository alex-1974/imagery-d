# Independent reader consumer probes

These two external programs were independently written by authorized review
agents unfamiliar with implementation work for #220. They are retained as
consumer regressions; they do not establish human or independent-operator
acceptance, full numerical qualification or optimized performance.

```sh
dub run --root=tests/documentation_review/owned --compiler=dmd-2.111.0 --build=debug --force
dub run --root=tests/documentation_review/core --compiler=dmd-2.111.0 --build=debug --force
```

Repeat with `ldc-1.43.0`. Debug mode keeps the reader's assertions active.
Owned covers resize/convolution/threshold/transform contracts; core covers
raster/ranges, ownership, components/graphs, matching and histograms. Other
one-off I/O/display/orientation/contact probes and findings are described in
the retained review reports; no binary fixtures or large logs ship here.
