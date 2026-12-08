# Code layout for maintainers

Use this map to find an operation's public entry point and the implementation
that supports it. Caller-facing choices are documented in
[choosing an API](how-to/choose-an-api.md); this page is for changing the code.

| Source area | Responsibility |
| --- | --- |
| `imagery/package.d` | Common public imports |
| `imagery/presentation/` | Levels, brightness/contrast, exposure and curves |
| `imagery/analysis/{filters,edges,morphology,segmentation,indices}.d` | Small navigation modules forwarding common operators |
| `imagery/analysis/primitives.d` | Shared basic implementations and advanced staged/parallel forms |
| `imagery/analysis/feature_regions.d` | Source/result contracts, region engine and feature descriptors |
| `imagery/analysis/feature_parameters.d`, `feature_requests.d` | Typed settings and cooperative requests |
| `imagery/analysis/feature_worker32.d` | Prepared scoped worker interface |
| `imagery/analysis/{row_kernels,window_kernels,path_kernels,feature_structure,feature_output32}.d` | Shared implementation calculations and output policies; not part of the published API documentation |
| `imagery/analysis/{color_slic,feature_components,region_graph}.d` | Color clustering, connected labels, measurements and adjacency |
| `imagery/analysis/{structure_tensor,hessian_lines,cost_path,lazy_cost_path}.d` | Specialized analysis with explicit workspaces |
| `imagery/compositing/` | Alpha/validity-aware compositing |
| `imagery/pyramid/`, `imagery/mosaic/` | Overview policy, quality/validity and registered image assembly |
| `imagery/materialization.d`, `imagery/io.d` | Conversion specifications and default imageio integration |
| `imagery/convolution.d`, internal `imagery/gaussian_kernel.d` | Prepared numeric direct/separable kernels, explicit borders/masks, and channel/straight-RGB luminance unsharp; Gaussian coefficients shared with tensor analysis |
| `imagery/contours.d` | Ordered source-coordinate cell rings and scalar isolines with immutable geometry, label hierarchy, explicit digital topology and bounded full-domain construction |
| `imagery/contour_geometry.d` | Opt-in published geo-d simplification and individual-ring validation; no full polygon-topology claim or mandatory core dependency |

| `imagery/watershed.d` | Typed marker-controlled flooding with fixed-capacity priority queue, explicit FIFO plateaus, protected uint IDs and optional conflict barriers; distinct from the existing approximate feature |
| `imagery/mask_topology.d` | Whole-domain exact-metric distance provenance, Guo–Hall thinning, component cleanup, reconstruction and explicit binary footprints; reuses raster owners and component engine |

| `imagery/color_ops.d` | Explicit straight-RGB correction using color-d, immutable numeric/3D LUTs and linear-premultiplied scalar palettes; point operations reuse raster owners and threshold measurement contracts |
| `imagery/threshold.d`, internal `imagery/threshold_histogram.d` | Fixed/range masks, exact-tie global Otsu and bounded adaptive mean/Gaussian/Sauvola over declared measurements |
| `imagery/resize.d`, internal `imagery/sampling.d` | Immutable coefficient plans, typed antialiased resize, thumbnails and owned overview delivery; shares exact axis math with mosaic/nearest |
| `imagery/transform.d` | Exact orientation and pixel-grid metadata, affine/projective inverse sampling, explicit borders and reconstruction footprints; reuses resize color/kernel policies |
| `imagery/matching/{features,pair,sift}.d`, `native/sift_bridge.cpp` | Immutable local descriptors, exact pair/geometry verification and opt-in native extraction; catalog orchestration stays outside the library |

raster-d owns raster storage, views, layouts and generic tile mechanics;
color-d owns color models and conversions. Keep image-domain calculations here
without introducing a second raster owner, decoder or application scheduler.
The [ADRs](adr/) record decisions and boundaries.

## Documentation and verification

Source Ddoc is the public contract. Module introductions identify the caller's
starting points; detailed mathematical/lifetime requirements remain attached to
the symbols that need them. Internal helper modules point applications to the
public interface rather than exposing a second application entry point.

Tests are grouped by contract, consumer behavior, corpus, precision and
performance. Documentation programs are extracted from their Markdown source;
public Ddoc examples run in the module suites. The compiler-JSON gate checks
public declarations before rendering and verifies the generated symbol pages.
See [CONTRIBUTING](../CONTRIBUTING.md) for exact commands.
