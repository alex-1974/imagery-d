# ADR 0037 — Ordered image boundaries and explicit geometry admission

Accepted for #244, 2026-12-07; extends ADRs 0030, 0034 and 0036.

Admit opt-in imagery.contours over byte masks, uint labels and typed scalar
measurements. Mask/label boundaries follow pixel-cell edges at center coordinates
plus/minus one half. They are directed with the named foreground/label on the
right in a downward-y image: exterior rings have positive signed area, holes
negative. Diagonal foreground contacts split into separate four-connected
interiors; rings may touch at vertices and are not silently advertised as valid
simple polygons. Shared label boundaries are emitted twice with opposite direction.
Zero labels are background; availability is independent of label values/alpha.

The explicit ROI is the complete domain. Boundary rings close at that domain,
with domain-edge/unknown-contact flags. Unknown cells are excluded, not asserted
to be observed background. Output coordinates remain source-view coordinates;
retain prior offsets externally after zero-origin raster operations. Canonical
rings start at their lowest row/column vertex. Per-label containment records
holes/nested islands; a hole of one label can contain another label. No geographic
membership, CRS conversion or label inference is admitted.

Mask extraction uses directed unit edges, deterministic right-turn continuation,
integer grid containment and cell-area integration. These are image-grid
operations, not another general geometry engine. Exact pixel boundaries retain
all edge vertices, explicit repeated closure, exact cell area/perimeter and label
provenance. Coordinate extent is bounded by 2^24 and pixel count by the uint
edge-index domain; all storage is checked before allocation. Parent lookup has
bounded caller-capped path/edge work and cooperative cancellation.

Scalar isolines use marching squares on pixel centers, strict/inclusive high
classification and explicit four/eight-connected high saddle policy. Missing
four-corner cells are omitted, so lines can end at domain/unknown boundaries.
Shared edge IDs join curves without approximate coordinate equality. Unique open arrivals/departures at coincident level-valued corners are joined
before zero-length geometry is compacted; ambiguous multiple arrivals/departures
retain edge-graph separation. Closed
loops retain orientation; scalar polylines do not invent a polygon nesting tree.
ThresholdInput/measurement and the shared tiny-hypot workaround are reused.

Outputs are immutable copied geometry values, separate from raster ownership.
ContourLimits caps geometry bytes, dynamic construction bytes, vertices and paths;
returned failures publish no partial value and leave inputs stable. Existing
RasterImageError covers input/domain/budget/cancellation failures. Allocation and
query exceptions propagate; metadata, fixed stack, allocator overhead and RSS
are excluded from payload bounds.

Optional imagery.contour_geometry uses the published geo-d 3.x public
Douglas–Peucker and allocation-free ring validation interfaces through a separate
`geometry` configuration. Default/no-io extraction gains no mandatory geometry
dependency. The callable remains discoverable and rejects disabled configuration.
Copied geo buffers/workspace are admitted explicitly. Repeated closing points are
removed before geo ring validation. Ring validity is distinct from complete
polygon/hole/label-mesh validity: positive-tolerance simplification does not claim
to preserve those relationships. Degenerate simplifications retain the original
path; label/source hierarchy is provenance, not a new unverified geometric fact.
No general polygon validator or RDP implementation is duplicated in imagery-d.

Qualify exact edge controls, nested labels/holes, diagonal/shared/border contacts,
scalar marching references, availability/closure/orientation, area/perimeter,
simplification error/validity limits, ownership/caps/cancellation, all compilers,
actual archives, independent reader examples and normal-release costs before
integration. Geo-d dependency publication and interface availability must be
verified before admitting the optional adapter.
