# Move from v0.4.0 to the 0.5.0 API

The 0.5.0 interface is an unreleased pre-1.0 compatibility change. Use a
consistent 0.5.0 candidate/develop checkout for the library and examples;
v0.4.0 retains its original interface and versioned reference.

## Check an operation's Result

Primitives such as Gaussian blur previously returned nothing. They now return
ImageOpResult, an alias of `Result!(void, ImageOpError)`. Check it explicitly:

```d
import imagery : gaussianBlur, ImageOpError;

void main() @safe
{
    float[] input = [0, 0.2, 0.8, 1];
    float[] output = new float[](input.length);
    auto result = gaussianBlur(input, 2, 2, 1.0f, output);
    assert(result.hasValue);

    auto invalid = gaussianBlur(input, 2, 2, -1.0f, output);
    assert(invalid.hasError);
    assert(invalid.error() == ImageOpError.invalidParameter);
}
```

Do not silently discard a Result. Its default state is empty, not successful.
Call `value()` only on success and `error()` only on failure.

## Take returned data from the success value

Owned operations such as `tryLevelsOwned` no longer take an output owner.
Keep the existing source, ROI, channel/settings, mask and budget arguments;
remove the final output parameter, check the returned Result and extract the
owner with `value()`. The [Levels tutorial](../tutorial/levels.md) is a complete
executable example. The owner remains valid after the Result is destroyed.

Do not compare old status return values with `LevelsError.none` or equivalent
sentinels. Error enums now contain failure reasons only; Result carries empty,
success and failure. This also applies to the migrated histogram, component,
region, SLIC, worker, presentation, pyramid, materialization and mosaic APIs.
Keep each operation's domain-specific error handling.

## Preserve operation-specific contracts

Image primitives use the shared ImageOpError domain. Wrong size, insufficient
output and invalid/nonfinite parameters are detected before writing. A
parallel execution failure can leave partial output. Other operations retain
their documented rollback/reset behavior; Result does not establish one
universal output guarantee.

Setup/validation methods still throw where documented. Boolean predicates
and per-pixel hot paths remain boolean; provider statuses such as
MosaicTileStatus are not error enums. The library still forwards imageio-d's
own ImageOpenResult and decoder errors.

On the qualified newer frontend, copying a whole Result containing an owner
still has an upstream SumType safety-inference limitation. Extract the owner
with `value()` and copy that retained owner when another reference is needed.
Keep owning Results in named local variables before checking them; the
qualified DMD 2.111 Release consumer uses an explicit scope to avoid an
observed temporary-cleanup crash in a chained predicate expression.
See [the exact construction boundary and compiler probes](../result-ownership.md).
