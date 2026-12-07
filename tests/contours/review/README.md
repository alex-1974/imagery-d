# Independent core review evidence

Original agent programs, logs, manifests and relevant source snapshots are retained
without changing their content. Logs describe their historical absolute /tmp and
registry paths. Only relevant historical contour/adapter sources are copied; all
other imagery sources were unchanged at commit 96e89f38e1d44281f1ff1100b95bcc7ba124ad13.
The report states exact reviewed hashes and limits. Source snapshots are evidence,
not extra production modules or automatically selected DUB source files.

For a portable rerun against the current tree, copy one program (probe.d,
contracts.d, edge-cases.d, resolved.d or geometry.d) to its own DUB consumer's
source/app.d. Depend on imagery-d at this repository path; select no-io, except
geometry.d selects geometry. Run with DMD 2.111.0 and LDC 1.43.0 debug. The original
build.py/verify-reviewed.py retain the original registry/include arguments, which
require their recorded paths. No binary or object output is committed.
