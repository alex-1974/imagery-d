# Scoped independent provider review: F1 correction

Provider reviewed: `9ba87c56fee4e2a0a16e4a205dea520e9c000032` in `/home/alexander/Dokumente/ChatGPT/imageio-0.1.2-readiness`, against `b9b922948a335464981cfbbe1d665d76cfb9aed1`.

## Small provider diff check

No actionable defect found in this correction. `TiffImageInfo.hasSubIfds` records occurrence of tag 330, independently of zero count. `subIfdCount` retains the raw count of its first occurrence, including duplicates. Both classic and BigTIFF switches implement the same rule, and count remains ulong in the BigTIFF path. The default absent state is false/zero. No additional byte read, allocation, type validation, child traversal or overview support is introduced. Public comments accurately constrain these fields to raw technical facts.

The repository's AGENTS/README/ROADMAP/RESEARCH were read. All nine canonical workspace policy files match hashes from the earlier policy review; `policy-identities.json` records that check. The tracked regression additions cover presence/count/endian propagation through inspection, planning and decoding; the author-reported six-cell/99-native+20-metadata result was not rerun or counted as independent evidence here.

## Public metadata sample check

A private consumer was built from an exact `git archive` of the provider, with private copies of released transport 0.2.1, compression 0.3.0, containers 0.3.1 and error 0.4.2. No sibling repository or shared dependency cache was built or modified. `dub-describe.json` retains resolved paths. Two targeted checked-optimized builds were used: DMD 2.111.0 and LDC 1.43.0. This is a small public-API smoke, not a repeated full qualification matrix.

Both executables pass all 32 independently encoded fixtures: classic/BigTIFF x little/big endian x absent, zero-count, self pointer, unbacked two-entry declaration, duplicate zero-first, duplicate three-first, invalid type zero, and maximal raw count (uint.max or ulong.max). Each case verifies exact presence/count at `inspect`, `planRegion`, and `decodeRegion.sourceInfo`, plus unchanged base pixels [7,11,13,17]. Huge counts and nonexistent child offsets do not trigger traversal or count-sized allocation in these exercised paths. No general hostile-input or resource proof is inferred.

The first probe attempt exposed an error in my fixture encoder's big-endian BigTIFF inline LONG placement. It was corrected to place the four-byte value at the start of the eight-byte inline field. `probe-initial.py`, `initial-fixtures/` and `initial-dmd-*` preserve the failed harness attempt; it was not a provider failure and is not included in the 32 passing cases. Final results are `dmd-result.json` and `ldc-result.json`, with source/generator, expected values, requests and full output retained.

## Limits

No source edits, DDox, publication, release action, broad matrix, or GUI acceptance. This provider check alone did not close the application finding; application closure against frozen Dunia `a0e7766c361b827f50c1d65ea5d9f42d763f8614` is recorded separately in `/tmp/dunia-f1-closure-a0e7766/report.md`.
