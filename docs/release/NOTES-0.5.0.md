# imagery-d v0.5.0

Unreleased candidate notes. The latest published version remains v0.4.0.

This minor version changes the pre-1.0 source API. Fallible operations now
return error-d Result values, so callers can distinguish success, a specific
failure and a default empty value. Image primitives share ImageOpError;
independent domains keep their own error enums. Owned operations return the
owner as their success value rather than filling an output parameter.

Check `hasValue` or `hasError`; obtain the output with `value()` or the reason
with `error()`. Remove comparisons with the old success/default sentinels.
See the [migration guide](../how-to/migrate-0.5.md) and
[construction limits for owned results](../result-ownership.md).

Invalid size, short output and invalid/nonfinite parameters are reported
before primitive output is written. Parallel execution failures can leave
partial output. Setup exceptions, scalar predicates and callback/provider
statuses keep their documented contracts; Result is not inserted into pixel
hot paths or every boolean lookup.

The documentation now explains the public operations for consumers, aligns
installation with the shown API version and groups the reference homepage by
namespace. Rendered symbols, examples and stylesheet/script/icon resources
are checked by the documentation build.

Linux x86-64 remains the supported release platform with frontend floor 2.111.
The candidate uses error-d 0.4.2 through range `~>0.4.1`; other dependency
ranges retain their v0.4.0 values. No DUB registration, stable ABI, universal
60-fps guarantee or completed Dunia/manual-scene acceptance is claimed.
