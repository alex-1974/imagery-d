# Using imagery-d

Start with decoded image samples, choose an operation, and decide whether its
result can use your existing buffers or needs an independently owned raster.

| Your question | Read |
| --- | --- |
| How do I add the library to a project? | [Installation and configurations](how-to/install.md) |
| How do I adjust a decoded RGB image? | [Levels tutorial](tutorial/levels.md) |
| Which entry point should I use? | [Choose an API](how-to/choose-an-api.md) |
| How do I combine typed raster operators? | [Raster operators (develop additions)](how-to/raster-operators.md) |
| How do I apply custom kernels or sharpen an image? | [Convolution and unsharp (develop addition)](how-to/convolution.md) |
| Classify scalar measurements and build masks | [Thresholding](how-to/thresholding.md) |
| Extract ordered boundaries, holes and scalar curves | [Contours and geometry](how-to/contours.md) |

| Separate touching objects from explicit markers | [Marker watershed](how-to/watershed.md) |
| Measure distances, thin and clean binary regions | [Mask topology](how-to/mask-topology.md) |

| Correct RGB, apply lookup tables or colorize measurements | [Color operations (develop addition)](how-to/color-operations.md) |
| Orient, deskew or warp an image | [Image transforms](how-to/transforming.md) |
| How do I resize, crop a thumbnail or generate overviews? | [Resizing (develop addition)](how-to/resizing.md) |
| How do I find the original of a cropped/edited image? | [Local matching (develop addition)](how-to/local-matching.md) |
| How do UFCS and Phobos ranges compose? | [UFCS and ranges (develop additions)](how-to/ufcs-and-ranges.md) |
| How do I read or write an image? | [Image I/O](how-to/image-io.md) |
| How do I request reusable image features? | [Feature requests](how-to/features.md) |
| What do masks, regions and borrowed outputs mean? | [Image data](concepts/image-data.md) |
| What does a term mean here? | [Glossary](glossary.md) |
| What are the numerical and performance limits? | [Accuracy and validation](accuracy-and-validation.md) |

The UFCS/range, raster-operator, resizing, convolution, thresholding, transform,
mask-topology, color-operation, contour, marker-watershed and local-matching guides include additions after v0.5.0.
Check each guide’s introduction before using its APIs with a released dependency. The
[migration guide](how-to/migrate-0.5.md) explains the changes from v0.4.0. The
[v0.5.0 reference](https://alex-1974.github.io/imagery-d/v0.5.0/) contains the
complete contracts for that release. To build this checkout's reference, run
`bash tools/build-docs.sh` from the repository root
and open `build/ddox/site/index.html`.

For implementation work, start with [CONTRIBUTING](../CONTRIBUTING.md) and the
[code layout](ARCHITECTURE.md). Design rationale lives in [ADRs](adr/);
measurements and experiments live in the
[released evidence](https://github.com/alex-1974/imagery-d/tree/v0.4.0/docs/benchmarks)
and [research repository](https://github.com/alex-1974/imagery-d-research).
