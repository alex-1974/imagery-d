/++
Choose the best eligible image source using supplied quality facts. Call
`trySelectSourceQuality` with the declared quality values; ties are resolved
deterministically. Pixel validity and NoData decisions are handled
separately.
+/
module imagery.pyramid.source_quality;

import imagery.result : Result;

/++
 Supply an explicit quality score and eligibility flag. `.init` is ineligible with a NaN score; quality is not inferred from pixels.
+/
struct SourceQuality
{
    /// Higher values are preferred.
    double score;
    /// True when the candidate is eligible for selection.
    bool eligible;
}

/// Select the first highest-scoring eligible source.
@safe unittest
{
    SourceQuality[3] choices=[SourceQuality(0.5,true),SourceQuality(1,true),SourceQuality(1,true)];
    const selected=choices[].trySelectSourceQuality();
    assert(selected.hasValue && selected.value()==1);
    choices[]=SourceQuality(0,false);
    const none=choices[].trySelectSourceQuality();
    assert(none.hasError && none.error()==SourceQualityError.noEligibleCandidate);
}


/++
 Why no source could be selected by quality.
+/
enum SourceQualityError : ubyte
{
    /++ No candidates were supplied. +/
    emptyCandidates,
    /++ An eligible candidate has a nonfinite quality score. +/
    invalidScore,
    /++ No supplied candidate is eligible. +/
    noEligibleCandidate
}

/++
 Choose the best of several image sources by a quality score that you supply.
 Each candidate carries a score (higher is better) and a flag that says whether it may be used at all. The function returns the index of the eligible candidate with the highest score. When several share the highest score, the first of them wins. Scores are never derived from pixels. A nonfinite score on an eligible candidate is an error; ineligible candidates are ignored entirely.

 Params:
  candidates = Scored candidates in order; ineligible ones are skipped.

 Returns:
 The index into `candidates` of the winner. `SourceQualityError.emptyCandidates` when the list is empty; `invalidScore` when an eligible candidate has a nonfinite score; `noEligibleCandidate` when no candidate is eligible.
+/
Result!(size_t, SourceQualityError) trySelectSourceQuality(
    scope const SourceQuality[] candidates)
@safe pure nothrow @nogc
{
    alias R = Result!(size_t, SourceQualityError);
    if (candidates.length == 0)
        return R.failure(SourceQualityError.emptyCandidates);

    bool found;
    size_t selected;
    double best;
    foreach (index, candidate; candidates)
    {
        if (candidate.eligible)
        {
            if (candidate.score != candidate.score ||
                candidate.score == double.infinity ||
                candidate.score == -double.infinity)
                return R.failure(SourceQualityError.invalidScore);
            if (!found || candidate.score > best)
            {
                found = true;
                selected = index;
                best = candidate.score;
            }
        }
    }
    if (!found)
        return R.failure(SourceQualityError.noEligibleCandidate);
    return R.success(selected);
}

@safe pure nothrow @nogc unittest
{
    SourceQuality[3] values = [
        SourceQuality(0.8, true), SourceQuality(1.0, true),
        SourceQuality(1.0, true)
    ];
    const selected = trySelectSourceQuality(values[]);
    assert(selected.hasValue && selected.value() == 1);
}

@safe pure nothrow @nogc unittest
{
    SourceQuality[2] values = [
        SourceQuality(10, false), SourceQuality(20, false)
    ];
    const none = trySelectSourceQuality(values[]);
    assert(none.hasError && none.error() == SourceQualityError.noEligibleCandidate);
    SourceQuality[1] invalid = [SourceQuality(double.nan, true)];
    const bad = trySelectSourceQuality(invalid[]);
    assert(bad.hasError && bad.error() == SourceQualityError.invalidScore);
    const empty = trySelectSourceQuality(null);
    assert(empty.hasError && empty.error() == SourceQualityError.emptyCandidates);
}
