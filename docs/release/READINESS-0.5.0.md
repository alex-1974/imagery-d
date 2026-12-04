# v0.5.0 qualification requirements

This record describes qualification, not an actual release. The source
baseline and stabilization sequence are in [the plan](PLAN-0.5.0.md).

The `6692b08` technical candidate passed all seven exact-head PR workflows
and twelve clean cells; both initial and isolated validation runs are recorded
in #233. The annotated freeze/api-0.5.0 checkpoint retains that API. The
[publication procedure](PUBLISH-0.5.0.md) now defines final metadata/workflow
qualification and post-publication acceptance. Every final publication head
must pass again; the checkpoint's results do not waive those checks.

| Gate | Required candidate evidence |
| --- | --- |
| Integration | PR #232 merged into GitHub develop; release/0.5 starts at that integrated state. |
| Clean dependencies | Twelve hosted cells: six controlled compilers, each with default and no-io, without local dependency substitutions; every resolved graph matches DEPENDENCIES-0.5.0.json. |
| API/lifetime | Strict positive controls, negative escape/mutation controls, owner extraction/lifetime tests and consumer regressions. |
| Numeric/resource | Feature/component/region references, materialization, precision and retained resource/rollback gates on the exact candidate. |
| Documentation | Full Ddoc/HTML, actual Markdown examples, grouped module overview and complete local assets. |
| Source package | Actual git archive, MIT/metadata inspection, verified checksums and separate default/no-io consumers without changing the shipped manifest. |
| Exact-head workflows | All seven workflows named in PLAN-0.5.0.md must succeed on the current promotion PR head; parent, push-only or older-head evidence does not substitute. |
| API checkpoint | Technical audit accepted, then annotate freeze/api-0.5.0 without moving existing checkpoints. |
| Independent review | Existing explicit pre-1.0 waiver applies only to #220; it does not waive any technical gate. |
| Publication | Separate deliberate decision; no v0.5.0 tag, main promotion, GitHub Release or stable Pages change is implied by candidate qualification. |

The promotion PR's exact-head checks and retained workflow artifacts record
the live candidate status. Local feature-source tests are inherited evidence,
not proof that clean hosted qualification has completed. Missing or failed
checks remain blockers rather than being described as passed.
