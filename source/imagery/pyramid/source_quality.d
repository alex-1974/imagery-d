/++
Choose the best eligible image source using supplied quality facts. Call
`trySelectSourceQuality` with the declared quality values; ties are resolved
deterministically. Pixel validity and NoData decisions are handled
separately.
+/
module imagery.pyramid.source_quality;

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

/// Select the first highest-scoring eligible source and preserve the previous result on failure.
@safe unittest
{
    SourceQuality[3] choices=[SourceQuality(0.5,true),SourceQuality(1,true),SourceQuality(1,true)];
    size_t selected=99;
    assert(trySelectSourceQuality(choices[],selected)==SourceQualityError.none && selected==1);
    choices[]=SourceQuality(0,false);
    assert(trySelectSourceQuality(choices[],selected)==SourceQualityError.noEligibleCandidate && selected==1);
}


/++
 Report quality-selection status. `.init` is notAttempted, not success.
+/
enum SourceQualityError : ubyte
{
    /++ No operation has completed; this is the default sentinel. +/
    notAttempted,
    /++ The operation completed successfully. +/
    none,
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
  published = Output: index into `candidates` of the winner; changed only on success.

 Returns:
 `SourceQualityError.none` on success; any other value names the failure.
+/
SourceQualityError trySelectSourceQuality(
    scope const SourceQuality[] candidates,
    ref size_t published)
@safe pure nothrow @nogc
{
    if (candidates.length == 0)
        return SourceQualityError.emptyCandidates;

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
                return SourceQualityError.invalidScore;
            if (!found || candidate.score > best)
            {
                found = true;
                selected = index;
                best = candidate.score;
            }
        }
    }
    if (!found)
        return SourceQualityError.noEligibleCandidate;
    published = selected;
    return SourceQualityError.none;
}

@safe pure nothrow @nogc unittest
{
    SourceQuality[3] values = [
        SourceQuality(0.8, true), SourceQuality(1.0, true),
        SourceQuality(1.0, true)
    ];
    size_t selected = 99;
    assert(trySelectSourceQuality(values[], selected) ==
        SourceQualityError.none && selected == 1);
}

@safe pure nothrow @nogc unittest
{
    SourceQuality[2] values = [
        SourceQuality(10, false), SourceQuality(20, false)
    ];
    size_t selected = 77;
    assert(trySelectSourceQuality(values[], selected) ==
        SourceQualityError.noEligibleCandidate && selected == 77);
    SourceQuality[1] invalid = [SourceQuality(double.nan, true)];
    assert(trySelectSourceQuality(invalid[], selected) ==
        SourceQualityError.invalidScore && selected == 77);
}
