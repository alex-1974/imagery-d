/++
Process image samples with the common imagery-d operations. Start with `import
imagery;` for filters, tone adjustments, statistics, compositing and basic
segmentation. Import the feature engine, color SLIC and region-graph modules
directly when those operations are needed.

Calling forms:
Imported free functions can also use their first argument as a UFCS receiver:
`gaussianBlur(source, width, height, sigma, output)` and
`source.gaussianBlur(width, height, sigma, output)` call the same operation.
The examples on `gaussianBlur`, `tryLevelsOwned` and the other operation pages
show this form with real inputs. Check the returned status before reading an
explicit output; a status is not the image input for the next operation.
Stateful workspace methods remain ordinary member calls.

Reference navigation:
$(UL
$(LI $(LINK2 imagery/analysis/primitives/gaussianBlur.html, Smoothing and edges): Gaussian, median, bilateral and guided filtering.)
$(LI $(LINK2 imagery/presentation/levels/tryLevelsOwned.html, Levels): independently owned tone adjustment.)
$(LI $(LINK2 imagery/analysis/rgb_histogram/tryRgbHistogram256.html, RGB histograms): counts, matching and tone maps.)
$(LI $(LINK2 imagery/materialization.html, Materialization): decoder components and retained rasters.)
$(LI $(LINK2 imagery/pyramid/overview_selection/trySelectOverviewLevel.html, Overview selection): resolution for a whole-image target.)
$(LI $(LINK2 imagery/mosaic/multiresolution.html, Registered mosaics): explicit grid and quality policy.)
)
Direct imports for additional families:
$(UL
$(LI $(LINK2 imagery/raster_ops.html, Typed raster operations) and $(LINK2 imagery/ranges.html, sample/row/tile ranges).)
$(LI $(LINK2 imagery/analysis/feature_regions.html, Feature engine), $(LINK2 imagery/analysis/color_slic.html, color SLIC) and $(LINK2 imagery/analysis/region_graph.html, region graphs).)
$(LI $(LINK2 imagery/resize.html, Resize), $(LINK2 imagery/convolution.html, convolution), $(LINK2 imagery/threshold.html, thresholding) and $(LINK2 imagery/transform.html, geometric transforms).)
)
+/
module imagery;
public import imagery.result;
public import imagery.presentation.levels;
public import imagery.presentation.brightness_contrast;
public import imagery.presentation.exposure_curves;
public import imagery.analysis.rgb_histogram;
public import imagery.presentation.luminance_stretch;
public import imagery.materialization;
version (imageio_io)
    public import imagery.io;
public import imagery.pyramid.overview_selection;
public import imagery.pyramid.source_quality;
public import imagery.mosaic.decoded_tile_mosaic;
public import imagery.mosaic.overlap_blend;
public import imagery.mosaic.validity_policy;
public import imagery.compositing.source_over;
// Keep the package facade focused on consumer-facing, established operation
// names. Parallel/partitioned kernels and intermediate Canny stages remain
// available from `imagery.analysis.primitives` for advanced consumers without
// expanding the default import surface.
public import imagery.analysis.filters;
public import imagery.analysis.edges;
public import imagery.analysis.morphology;
public import imagery.analysis.segmentation;
public import imagery.analysis.indices;
