# Consumer scene/reference recovery for #187

Audit date: 2026-12-07. Independent agent review under the maintainer's operator,
using existing chats/projects, scene files and review/export tooling. This is a
bounded provenance search, not new algorithm qualification or human approval.
Private chat transcripts and unrelated personal files are not included here.

## Result

Real scenes and partial human feedback survive. A complete image-pinned,
coordinate-linked reference set for paths, shore/water and building edges was
not located. #187 and parent #181 remain open. The evidence supports neither
claiming that no human review ever happened nor treating old generated masks,
OSM proxies or endpoint exports as approved image truth.

| Evidence recovered | What it establishes | Missing acceptance binding |
| --- | --- | --- |
| Historical bridge path explicitly confirmed on 2026-11-11 | Qualitative approval of anchors/path on the northern lane; OSM way 371685474, segment 1; endpoints (714.29,775.26) and (361.5,965.82) | Original reviewed image/overlay, trace export, image digest and current integrated run |
| Two byte-identical corridor endpoint exports, SHA-256 b67e4552963c7ce6f4e35b7ff8bbae634e85db9bccf8aa51f16bc8e65ba67b9f | One genuine manual selection: (1028.0797320683773,771.0652600130707) to (1011.7608037948679,602.9811927509621) | Correct reference curve; later tracker variants were rejected for wrong junction/building crossings |
| Historical road and building rejections | Concrete negative examples and failure descriptions | Retained output/image digest binding and approved replacement geometry |
| Permanent urban/water and international scene candidates | Source pixels, dimensions, extents and OSM proxy material exist | Reviewed shore/water reference geometry; a bridge-road judgment is not water approval |
| Three Austrian resolution profiles | Building detection is explicitly disabled at the supplied coarse resolution | Approved image-aligned building-edge reference and suitable resolution |

The original reviewed `/tmp/dunia-vision-esri-aoi` image and overlays are missing.
A later permanent Kaisermühlen download used the same requested AOI, but equal
geographic names or requested bounds do not prove equal exported pixels/extent.
Do not silently move old annotations onto that redownload.

## Recoverable source candidates

Paths below are relative to the existing `geo-research-d` consumer research tree
under the maintainer's `dunia-libs` workspace. No dirty sibling was changed.
All four retained primary scenes have 2048 by 1229 pixels.

| Relative image | SHA-256 |
| --- | --- |
| data/multi-aoi/marchfeld/esri.png | 4f60cb726ba7b9c6e993995598212bb681c05789ead5cec2f3272265b901289f |
| data/multi-aoi/wienerwald/esri.png | 401cfcf4debe5955fae686123145ccb45b60927e6147b814b547a025cf824677 |
| data/multi-aoi/semmering/esri.png | c70db459b7e52a07938c9d0091cb062584aeee4de9d1e0fd29ffffe2c18dd458 |
| data/kaiser-muehlen-esri/kaiser-muehlen-esri.png | 014655a45af5f39cbaba755435f76e743270e5a13f878dfb37c89e0927619dc8 |

International candidates include `data/multi-region-aoi/netherlands-wet/esri.png`
with sibling extent and clipped OSM references. These are candidates, not an
accepted manually reviewed corpus. No imagery files or third-party datasets are
copied into this repository.

## Coordinate and label traps

The three Austrian `extent.json` files store actual returned export extents,
which differ from requested bounds. A bounded independent sample of OSM vertices
found old `osm-pixels.csv` discrepancies up to 189.864950, 104.225120 and 316.007527
pixels respectively. Corrected `osm-pixels-clipped.csv` and negative CSV samples
agree with the stored extent transform within 0.01 pixel rounding. This verifies
a sampled coordinate calculation, not visual/temporal image truth or all vertices.
Do not mix stale and corrected references.

`research/osm-observation/tools/create_review_set.py` generates empty `label`
fields and red candidate lines. No filled replacement review table was located.
`corridor_review.html` exports only image/start/end; its straight preview line is
not a traced reference path. Existing building overlays/NPZs are model outputs,
including rejected hypotheses. `osm-negative-masks.npz` and distance-generated
labels are OSM supervision/proxies, not reviewed image classes.

## Concrete remaining acceptance

1. Bind each chosen current scene to source hash, dimensions, actual extent/grid,
   overview level, parameters and integrated library/consumer revision.
2. Retain correct coordinate-linked paths, shore/water and building-edge markings,
   positive/negative/uncertain decisions, reviewer identity and review time.
   Historical approved bridge feedback and rejected variants stay historical
   records until their original image/output identity is recovered or replaced.
3. Run the actual multi-tool consumer on those reviewed cases. Measure false
   candidates, continuity/orientation, shared feature reuse and corridor runtime/
   memory. Library pixel/reference qualification alone does not close this gate.

The search covered the relevant dirty imagery/Dunia/geo-research trees, surviving
review/export candidates in Downloads and temporary directories, Codex project
and chat inventories, the identified complete historical path-design chat, and
returned relevant ChatGPT project chats. It was not an exhaustive search of every
historical attachment, archive, device or private chat. Detailed local audit and
its exact provenance remain available to the maintainer; this public disposition
contains only facts necessary for the issue's acceptance boundary.
