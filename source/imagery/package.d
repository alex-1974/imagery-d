/++
Process image samples with the common imagery-d operations. Start with `import
imagery;` for filters, tone adjustments, statistics, compositing and basic
segmentation. Import the feature engine, color SLIC and region-graph modules
directly when those operations are needed.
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
