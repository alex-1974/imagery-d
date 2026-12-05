/++
Choose a supplied image overview for a target resolution. Call
`trySelectOverviewLevel` with grids covering the same logical extent and
compatible alignment. The result reports when even the finest available level
cannot meet the requested sampling density.
+/
module imagery.pyramid.overview_selection;

import imagery.result : Result;

/++ Dimensions of one available overview grid.

 A level list is ordered from finest to coarsest. Width and height must both
 be non-increasing, and at least one dimension must strictly decrease at each
 step. Arbitrary non-power-of-two levels and monotonic anisotropic levels are
 valid.
+/
struct OverviewLevel
{
    /// Number of samples across the common logical extent.
    size_t width;
    /// Number of sample rows across the common logical extent.
    size_t height;
}

/// Choose an existing resolution without undersampling the target.
@safe unittest
{
    OverviewLevel[3] levels=[OverviewLevel(1024,1024),OverviewLevel(512,512),OverviewLevel(256,256)];
    const selection=levels[].trySelectOverviewLevel(400,400);
    assert(selection.hasValue);
    assert(selection.value().index==1 && selection.value().avoidsUndersampling);
}


/++ Result of selecting one entry from the caller's level list. +/
struct OverviewSelection
{
    /// Zero-based index into the exact level list supplied to selection.
    size_t index;
    /++
     True when the selected level has at least the target width and height.
     False means even the finest available level undersamples the requested
     target on one or both axes; index is then zero.
    +/
    bool avoidsUndersampling;
}

/++ Why `trySelectOverviewLevel` could not choose a level. +/
enum OverviewSelectionError : ubyte
{
    /// Target width or height is zero.
    invalidTarget,
    /// No available level was supplied.
    emptyLevels,
    /// A level is empty, duplicated or not ordered finest to coarsest.
    invalidLevels
}

/++
 Pick the smallest version of an image that is still detailed enough for a given output size.
 A pyramid stores the same image several times at falling resolution. Reading a coarse level is cheaper, but a level that has fewer samples than the output needs would look blurry. This function walks the levels and returns the coarsest one whose width and height are both at least the target size.

 Both the target and every level describe sample counts over the same image extent. If no level is large enough, the finest level (index 0) is selected and `avoidsUndersampling` is false, so the quality loss is explicit. The complete list is validated before anything is published: an empty list, an empty target, empty or duplicate dimensions, or a level that grows on either axis are errors. No raster is read and nothing is allocated.

 Params:
  levels = Available levels, ordered from finest to coarsest, each strictly smaller than the one before on at least one axis and never larger on either.
  targetWidth = Number of samples needed horizontally over the whole image extent.
  targetHeight = Number of samples needed vertically over the whole image extent.

 Returns:
 The chosen level index and whether it avoids undersampling. `OverviewSelectionError.invalidTarget` for a zero target; `emptyLevels` for an empty list; `invalidLevels` for a malformed list.


 Example:
 ---
   OverviewLevel[4] levels = [
       OverviewLevel(4000, 3000), OverviewLevel(2000, 1500),
       OverviewLevel(1000, 750), OverviewLevel(500, 375)
   ];
   const selected = trySelectOverviewLevel(levels[], 800, 600);
   assert(selected.hasValue);
   assert(selected.value() == OverviewSelection(2, true));
   ---
+/
Result!(OverviewSelection, OverviewSelectionError) trySelectOverviewLevel(
    scope const OverviewLevel[] levels,
    size_t targetWidth,
    size_t targetHeight)
@safe pure nothrow @nogc
{
    alias R = Result!(OverviewSelection, OverviewSelectionError);
    if (targetWidth == 0 || targetHeight == 0)
        return R.failure(OverviewSelectionError.invalidTarget);
    if (levels.length == 0)
        return R.failure(OverviewSelectionError.emptyLevels);

    OverviewLevel previous = levels[0];
    if (previous.width == 0 || previous.height == 0)
        return R.failure(OverviewSelectionError.invalidLevels);
    foreach (index; 1 .. levels.length)
    {
        const current = levels[index];
        if (current.width == 0 || current.height == 0 ||
            current.width > previous.width ||
            current.height > previous.height ||
            (current.width == previous.width &&
             current.height == previous.height))
            return R.failure(OverviewSelectionError.invalidLevels);
        previous = current;
    }

    size_t selectedIndex;
    bool adequate;
    foreach (index, level; levels)
    {
        if (level.width < targetWidth || level.height < targetHeight)
            break;
        selectedIndex = index;
        adequate = true;
    }
    return R.success(OverviewSelection(selectedIndex, adequate));
}

/// Conventional short name for overview selection.
alias selectOverviewLevel = trySelectOverviewLevel;

@safe pure nothrow @nogc unittest
{
    OverviewLevel[4] levels = [
        OverviewLevel(4000, 3000), OverviewLevel(2000, 1500),
        OverviewLevel(1000, 750), OverviewLevel(500, 375)
    ];
    assert(trySelectOverviewLevel(levels[], 800, 600).value() ==
        OverviewSelection(2, true));
    assert(trySelectOverviewLevel(levels[], 1000, 750).value() ==
        OverviewSelection(2, true));
    assert(trySelectOverviewLevel(levels[], 100, 100).value() ==
        OverviewSelection(3, true));
    assert(trySelectOverviewLevel(levels[], 8000, 6000).value() ==
        OverviewSelection(0, false));
}

@safe pure nothrow @nogc unittest
{
    // Non-power-of-two and ripmap-like levels remain deterministic.
    OverviewLevel[5] levels = [
        OverviewLevel(4093, 3079), OverviewLevel(2047, 3079),
        OverviewLevel(2047, 1540), OverviewLevel(1024, 770),
        OverviewLevel(513, 385)
    ];
    assert(trySelectOverviewLevel(levels[], 1500, 700).value() ==
        OverviewSelection(2, true));

    OverviewLevel[2] huge = [
        OverviewLevel(size_t.max, size_t.max),
        OverviewLevel(size_t.max - 1, size_t.max)
    ];
    assert(trySelectOverviewLevel(huge[], size_t.max - 1, size_t.max).value() ==
        OverviewSelection(1, true));
}

@safe pure nothrow @nogc unittest
{
    OverviewLevel[1] valid = [OverviewLevel(10, 10)];
    assert(trySelectOverviewLevel(valid[], 0, 1).error() ==
        OverviewSelectionError.invalidTarget);
    OverviewLevel[] noLevels;
    assert(trySelectOverviewLevel(noLevels, 1, 1).error() ==
        OverviewSelectionError.emptyLevels);

    OverviewLevel[2] empty = [OverviewLevel(10, 10), OverviewLevel(5, 0)];
    OverviewLevel[2] duplicate = [OverviewLevel(10, 10), OverviewLevel(10, 10)];
    OverviewLevel[2] wider = [OverviewLevel(10, 10), OverviewLevel(11, 5)];
    OverviewLevel[2] taller = [OverviewLevel(10, 10), OverviewLevel(5, 11)];
    foreach (list; [empty[], duplicate[], wider[], taller[]])
        assert(trySelectOverviewLevel(list, 1, 1).error() ==
            OverviewSelectionError.invalidLevels);
}
