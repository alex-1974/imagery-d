# Independent watershed core evidence

Original consumer, scripts, hashes, relevant snapshots and mutant controls are
retained. All are research/test files, never extra production modules. No binary
or object output is committed. Historical logs/scripts record their original
/tmp and compiler/cache paths. The current public core consumer can also run as
an ordinary dependency using this directory's dub.json, for example:

    dub run --root=tests/watershed/review --compiler=dmd-2.111.0 --build=release

The package path in the retained recipe is relative to this repository. Strict
private pack/canary probes and mutation scripts remain separate compiler tests;
see the qualification report for exact methods, diagnostics and limitations.
This was an independent agent review under the same operator, not human or
independent-organization acceptance.
