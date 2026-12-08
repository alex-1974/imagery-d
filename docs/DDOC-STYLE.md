# Writing public API documentation

Public Ddoc is the reference for callers. Read the implementation and its tests
before changing a contract. The same rules apply to root re-exports, supported
direct module imports, public members and enum values.

These repository rules apply the maintainer's workspace documentation draft to
imagery-d. Canonical workspace policies remain authoritative; the supplied draft
has not been installed as a new workspace-wide policy by this repository change.

## Separate readers and document types

The README answers what the library does, how to start and where to read more;
keep it below about 150 lines. Tutorials guide a first task. How-tos solve one
problem. Concepts explain models and trade-offs. The glossary defines the
vocabulary callers meet. Source Ddoc defines the exact API contract.

Keep implementation layout in `docs/ARCHITECTURE.md`, contributor procedures in
CONTRIBUTING, design rationale in ADRs, measurements in evidence reports and
user-visible version changes in the changelog. Consumer guides and reference
ship with the package; link repository-only evidence to a qualified release.

## Start modules with the caller's task

Open each public module with two to four sentences: what it does, where a caller
starts and what input/result choice matters. Name the entry points. Define a
term on first use or link to its definition in `docs/glossary.md`. Internal
modules direct application callers to the public API that uses them.

Put mathematical details, precision, lifetime restrictions and further facts in
named sections after the introduction. Keep caller-critical constraints visible.
Move development history and benchmark procedure out of module overviews.

## State each symbol's contract

Start with what the caller can do and when the operation is useful. Then state
its input domain, units, ownership, lifetime and failure behavior. Put numerical
and lifetime requirements before implementation notes. Keep essential safety
rules even when their explanation needs technical language.

For a callable, use `Params:` for each argument (including units, ranges and
whether it is read, written or retained), `Returns:` for a non-void result, and
`Throws:` for exceptions that can escape. Explain a void operation's effects in
the prose. Template arguments belong in `Params:` when they affect usage.
Do not advertise `nothrow`, `@nogc`, CTFE or deep lifetime enforcement unless the
signature and the corresponding probes establish the claim.

For a type, explain what `.init` means. In D, an uninitialized floating-point
field is NaN, not zero. For an error enum, distinguish its default member from
successful execution. Document numeric result validity separately from request
success and from orientation validity.

There is no library-wide `try` failure convention. Document each function:

- `out` parameters are reset to `.init` on entry; they cannot preserve a previous
  value. Failure can still leave subsequently assigned fields changed.
- A `ref` output is preserved on failure only when the implementation guarantees
  that. Working buffers can change even when a result remains unchanged.
- A status-returning function can allocate or propagate callback exceptions
  unless its signature and implementation establish otherwise.

Use short, concrete sentences. Introduce names such as working memory, revision,
validity and borrowed view where they first matter. Use the actual parameter
name in `Params:`; an existing parameter named `published` is still part of the
API. Describe it as the output parameter in prose. Reserve implementation history
and milestone names for ADRs or evidence reports. Words such as *candidate* can
be necessary domain terms; a global word blacklist cannot establish doc quality.

## Example of a useful contract

Before: “Noncopyable serial search retaining an independent float64 cost copy.”

After: “Find a minimum-cost route through an image cost grid. `prepare` copies
costs; later searches reuse working storage. Each edge costs its geometric
length multiplied by the arithmetic mean of its endpoint costs. NaN and positive
infinity block a cell; negative costs are rejected.”

The fuller comment then documents connectivity, step units, search windows,
failure state and a small executable route example.

## Executable examples

Prefer documented unittests using only supported public symbols. Show typical
use before error handling. Attach an example to each meaningful public type or
callable family; methods/accessors covered by that example do not need redundant
copies. Aliases link to the canonical operation and share its example. This
follows the workspace repository standard rather than mechanically duplicating
an example for every trivial member.

For a free-function family with an intended UFCS receiver, show that calling form
in its documented unittest. A representative ordinary/UFCS pair can explain
equivalence. Keep destinations, Result checks and lifetime boundaries visible;
do not turn status-returning operations into an unsupported fluent image chain.
Put the example on the canonical function or meaningful family type so callers
can find it in the generated API reference, not only in a separate guide or
compile-contract fixture. Native workspace methods need no UFCS wrapper.

Compile and run examples with DMD and LDC. Inspect the generated HTML as well:
comments and examples can compile yet attach to the wrong declaration. Keep the
Ddoc immediately before the declaration and the example after that declaration.
Put each documented enum value or field on a separate line; a trailing Ddoc can
attach to the previous declaration.

Give grouped public fields individual declarations and comments so that each
rendered field has its own meaning, unit and default-state rule. Preserve types,
initializers, order and layout. Field formatting must not silently change an
API or replace a per-field contract with repeated group prose.

README and guide programs are checked directly from their Markdown source by
`tools/verify-doc-examples.py`; do not maintain a second copy that can drift.
Examples with assertions run in debug mode so those checks are executed.

## Prose and vocabulary

Use active sentences and concrete verbs. Say what happens before describing
mechanism or limitations. Keep one idea per sentence and cut project-only terms
that do not help a caller. Use one term per concept, as recorded in the glossary.
Words such as color, output parameter, validity, revision and working memory
should not acquire different meanings between the README, guides and reference.

## Review and automated checks

Run `bash tools/build-docs.sh`. It compiles every source module to unfiltered
JSON, audits public declarations before filtering, then audits the rendered pages.
The coverage report lists declarations and documented examples per module. A
coverage pass establishes presence, not semantic accuracy or readability.

The build also installs the pinned DDox public resources and runs
`python3 tools/doc_static_assets.py build/ddox/site`. This checks stylesheet,
script and image references in HTML and image URLs in CSS, including nested
symbol pages. HTML-only checks cannot establish that a reference is usable.
Keep the upstream notices and checksum manifest in `tools/ddox-static/` when
upgrading the generator or its theme.

Review every public family with these questions:

1. Is its purpose and intended use clear?
2. Are inputs, units, ranges and source encoding explained?
3. Are outputs, validity and failure states explicit?
4. Are ownership, aliasing, lifetime and allocation constraints clear?
5. Are numerical details separated from implementation history?
6. Can a caller use it from its documented import without reading private code?

Record the reviewed surface, exceptions and validation in the PR and audit
report. Do not call an automated check or an author’s own review an independent
consumer review. Handle newly found behavior defects separately; documentation
must describe the implemented behavior without silently changing it.

The maintainer explicitly waived the separate independent readability review
for pre-1.0. Subsequently authorized independent review agents completed the
current family-level review; see the [retained coverage report](https://github.com/alex-1974/imagery-d/blob/068c7d7125de5fa7ae53e4d56e12e53353ef10f8/docs/qualification/reader-coverage-2026-12-08.md).
These are separate AI readers under the same operator, not human or
organizationally independent approval. New public families still receive the
six-question review. An author review records what was examined and tested,
and never claims to be independent. The historical 0.x release waiver does
not approve a future 1.0 release or freeze.

Documented unittest extraction checks balanced source bodies before DDox reads
the derived `docs.json`. Some supported frontend JSON end positions include the
following declaration. `tools/normalize-ddoc-unittests.py` corrects only those
source ranges; the original compiler `raw.json` remains available for the API
presence audit. Its correction report and lexer regressions are part of the build.
