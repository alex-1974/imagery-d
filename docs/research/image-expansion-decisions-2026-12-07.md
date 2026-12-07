# Restoration, shape voting and motion: measured research decisions

Research for #247, #249 and #250, 2026-12-07. General consumer interest is
accepted. These decisions concern admission of the measured mechanisms, not
whether consumers want the capabilities. They introduce no production API,
mandatory backend, release commitment, second raster owner or video runtime.

## Reproduction and domain

The retained generators use NumPy 2.5.5, SciPy 1.18.1 and scikit-image 0.26.0;
`tests/expansion-research/requirements.txt` pins the direct dependencies, including
Pooch 1.8.2 for the public sequence. In a separate environment:

```sh
python -m venv /tmp/imagery-expansion-oracle
/tmp/imagery-expansion-oracle/bin/pip install -r tests/expansion-research/requirements.txt
dub build --root=tests/expansion-research --compiler=ldc-1.43.0 --build=release --force
taskset -c 0 /tmp/imagery-expansion-oracle/bin/python tools/research-image-expansions.py --track restoration --consumer tests/expansion-research/imagery-research-baseline --output /tmp/restoration.json
taskset -c 0 /tmp/imagery-expansion-oracle/bin/python tools/research-image-expansions.py --track hough --output /tmp/hough.json
taskset -c 0 /tmp/imagery-expansion-oracle/bin/python tools/research-image-expansions.py --track flow --output /tmp/flow.json
```

Run from the repository root on Linux. First use of the sequence may download
its public data. Images/sequence files and generated binaries are not committed.
The Python program performs semantic comparisons and records observations;
its PASS marker means measurement completed, not a production correctness or
performance acceptance. The research consumer is outside the shipped package.

All measurements use 128x128 scalar Float32 images (binary edges for Hough),
three warmups and five timed rounds, CPU 0 affinity on an i7-9750H. Frequency,
thermal state and other system activity are not controlled. Timings are local
observations, not portable deadlines. Tracemalloc runs in a separate extra call;
it can omit native allocations. High-water RSS includes Python/imports and prior
cases and cannot establish per-operation scratch admission. Result-array bytes
are exact. D baselines use ordinary LDC 1.43.0 DUB release without a bounds-check
override; fixture construction, JSON transport and final serialization are
outside the timed operation. Existing D primitives use caller-preallocated
outputs; Python candidates allocate outputs. The records expose this difference.

The D baseline is identified by its recorded source/ELF hashes and the
`be828ae` analysis-primitives revision. Later transform additions do not change
that primitive source. The reproduction consumer source is retained verbatim.
No alpha/color association is inferred: these are scalar observations. Gaussian
noise is intentionally unclipped and can leave [0,1]. All measured quality cases
have complete finite availability; restoration/Hough candidates have no admitted
NoData-mask or straight-RGBA contract. A false edge in a missing band is not a
measurement of background there. Future color work must declare transfer,
association, channel treatment and availability rather than running these scalar
functions on alpha or missing placeholders.

## #247: non-local denoising — defer production admission

Fast non-local means uses patch size 5, search radius 6, known noise sigma, and
h equal to 0.8 or 1.2 times sigma. Controls are a smooth synthetic object, periodic
texture and the public-domain NASA astronaut photograph, converted to scalar
encoded grayscale and antialiased to 128x128. This is not calibrated radiometry.
Gaussian noise sigma is 0.03 or 0.08. PSNR uses a declared data range of one;
higher is better. Existing D controls use Gaussian sigma 1, fixed 3x3 median and
bilateral spatial sigma 1/range sigma 0.1, with their documented borders.

| Image | Sigma | NLM PSNR range (dB) | Best tested existing control (dB) | NLM median range (ms) |
| --- | ---: | ---: | ---: | ---: |
| synthetic-shapes | 0.03 | 46.33–47.00 | imagery-bilateral: 39.90 | 17.96–18.00 |
| synthetic-shapes | 0.08 | 39.18–39.57 | imagery-median: 29.17 | 17.57–17.93 |
| synthetic-texture | 0.03 | 35.25–35.41 | imagery-gaussian: 36.20 | 12.84–16.25 |
| synthetic-texture | 0.08 | 25.69–27.80 | imagery-gaussian: 31.79 | 18.47–19.29 |
| NASA-astronaut | 0.03 | 33.32–33.54 | imagery-bilateral: 32.83 | 14.73–15.84 |
| NASA-astronaut | 0.08 | 26.07–27.43 | imagery-median: 25.17 | 17.44–18.15 |

NLM materially improves these flat/photo examples, but both tested settings lose
to the existing Gaussian control on periodic texture, by up to about 6.1 dB at
sigma 0.08. Existing Gaussian costs about 0.22–0.25 ms, median about 2.2–2.3 ms,
and bilateral about 23 ms. NLM is a useful specialized candidate, not an automatic
replacement selected solely by estimated noise. Defer the current backend
wrapper: it lacks an admitted mask/color domain and enforceable working-storage
contract. This is not a claim that no bounded D implementation is possible.
Reopening requires a bounded patch/search API, explicit noise/model and
availability policy, detail-preservation controls and a measured reusable-state
tradeoff. No accepted implementation follow-up is hidden in this research closure.

### PSF deconvolution — reject the tested default; defer general restoration

Richardson–Lucy uses a known 7x7 uniform PSF, 10 or 30 iterations, no clipping,
and Poisson counts of 200 or 2000. A wrong 3x3 PSF is a deliberate failure probe.
Blur synthesis uses reflect borders while the tested solver supplies its own
boundary convention. This intentional mismatch probes boundary artifacts; it
precludes attributing every loss to the iterative method itself. Interior PSNR
(excluding eight border pixels) is retained separately; observation PSNR below
is over the complete image. Matching interior observation baselines are also
retained for comparison on the same support.

| Image | Counts | Observed PSNR | Correct PSF, 10 iter | Correct PSF, 30 iter | Wrong PSF, 30 iter |
| --- | ---: | ---: | ---: | ---: | ---: |
| synthetic-shapes | 200 | 24.83 | 24.42 | 19.49 | 19.93 |
| synthetic-shapes | 2000 | 26.43 | 25.08 | 20.65 | 23.40 |
| NASA-astronaut | 200 | 18.64 | 12.55 | 7.34 | 12.34 |
| NASA-astronaut | 2000 | 19.31 | 12.63 | 7.51 | 13.28 |

Ten-iteration interior results show real gains: NASA/200 counts improves from
18.4546 to 21.3494 dB and shapes/2000 from 25.2952 to 28.9327 dB. The boundary
policy therefore matters materially; these are not evidence of universal solver
failure. The tested complete-image outputs all lose PSNR versus observation; photo
overshoots reach 4.3% of pixels outside [0,1]. Ten iterations cost about 5.8–6.0
ms and thirty about 17.5–17.9 ms. Reject an unregularized default RL convenience
wrapper on this evidence. Defer a general deconvolution API pending matched
boundary/PSF provenance, noise-aware regularization/stopping, scalar/alpha rules,
mask handling and bounded state. These measurements do not select direct versus
FFT for a new implementation: only small 3x3/7x7 PSFs were tested, so a crossover
claim or a mandatory FFT dependency would be unsupported. They do not reject all
PSF-driven restoration. Existing smoothing is the denoising baseline; no current
imagery operation claims to invert blur.

## #249: line voting — defer; circle voting — defer

The consumer task is recovering explicit global line/circle geometry from an
edge map. Existing Sobel/Canny, orientation and Hessian responses provide local
strength/direction, not a global rho/theta hypothesis or circle center/radius;
comparing their local response as if it were the same detector is invalid.
The harness starts from supplied binary edges, isolating voting from edge
extraction. Weighted voting is not supplied by these candidates and is not
claimed as qualified.

Line controls have x=80 and y=32. The normal equation is
`x*cos(theta)+y*sin(theta)=rho`, image y increases downward, theta has 360 bins
in [-pi/2,pi/2), rho quantum is one pixel. Peak suppression uses five rho bins
and five angle bins, at most eight peaks, threshold 0.35 times the maximum vote.
Circle truth is center (x=70,y=64), radius 18; candidates search radii [12,18,24],
full-discrete-perimeter normalized votes, center suppression ten pixels, at most
five peaks and threshold 0.25 times the maximum. All choices are explicit and
reproducible, not statistically calibrated confidence. Circle peak ranking also
divides the already perimeter-normalized accumulator by radius
(`hough_circle_peaks(normalize=True)`), favoring smaller radii.

| Retained shape edges | Extra noise | Missing band | Line false peaks | Circle false peaks |
| ---: | ---: | --- | ---: | ---: |
| 1.0 | 0.0 | False | 0 | 0 |
| 0.5 | 0.01 | False | 0 | 1 |
| 0.25 | 0.02 | True | 2 | 4 |

Both known line locations and the best circle hypothesis have zero error on this
small corpus. For circles, the complete list includes errors for every returned
peak, not only the selected truth match. That success coexists with false shapes:
1% noise-only input returns eight line and five circle peaks; empty input returns
none. The noise-only maximum is eight votes for lines and about 0.0972 for the
normalized circle accumulator. A relative-to-maximum threshold alone therefore
always offers plausible-looking shapes even in this negative example.

Hough timing/tracing measures accumulator construction only; peak extraction
and suppression are excluded. It is not complete detector cost.

Line/circle accumulator storage is recorded separately from all returned arrays
and Python traced memory. Missing columns [50,65) remove observations but do not
renormalize perimeter/line support. Scores are votes, not probabilities or
object-class confidence. Current synthetic candidate kernel times are below one
ms; that does not admit a complete weighted, masked, budgeted D detector.
Defer line and circle production independently until an absolute-support and
mask-aware score/rejection contract is chosen and bounded accumulator/peak caps
are implemented. Preserve these controls to challenge any future admission.
Neither geometry recognition nor a new feature issue is committed by this
research disposition.

## #250: dense motion — defer production admission

The displacement maps reference center p to moving center p+(dy,dx), in pixels
on the supplied pair. This is not velocity: frame time is not supplied. iLK uses
radius 7 and ten warps; TV-L1 uses attachment 15, tightness 0.3, five warps and ten
iterations. Both use Float32 and their backend pyramids/default normalization.
No caller-owned/reusable pyramid workspace is exposed by these tested functions;
repeated calls include rebuilding hidden state. Consequently no reuse benefit is
established and no prepared-state speedup is claimed.

Synthetic texture has known zero motion, translation (dy=2,dx=-3), sinusoidal
deformation and a 40x40 occlusion. Deformation truth solves the inverse warp by
30 fixed-point iterations. Endpoint errors exclude twelve border pixels and
known occluded correspondences. The retained occlusion confidence test separately
examines occluded coordinates; it must not be hidden by that quality exclusion.

| Scene | Method | Mean EPE (px) | P95 EPE (px) | Median (ms) |
| --- | --- | ---: | ---: | ---: |
| zero | ilk | 0 | 0 | 77.55 |
| zero | tvl1 | 0 | 0 | 23.91 |
| translation | ilk | 0.000105158 | 0.000524995 | 76.90 |
| translation | tvl1 | 0.00626832 | 0.0182217 | 127.91 |
| deformation | ilk | 0.0353332 | 0.0700117 | 74.82 |
| deformation | tvl1 | 0.0731855 | 0.14283 | 147.00 |
| occlusion | ilk | 0.0354875 | 0.265399 | 75.90 |
| occlusion | tvl1 | 0.0121641 | 0.0398932 | 131.20 |
| flat-ambiguous | ilk | 3.60555 | 3.60555 | 77.75 |
| flat-ambiguous | tvl1 | 3.60555 | 3.60555 | 23.86 |

Flow timing/tracing measures the forward solver only. Reverse flow, warping
and consistency/confidence evaluation are excluded and require additional time
and storage. These are not measurements of the complete confidence workflow.

Forward/backward discrepancy below one pixel is only a heuristic. It labels
65.4% (iLK) and 97.2% (TV-L1) of occluded correspondences as confident here.
A constant pair with deliberately unobservable translation returns zero flow
and zero forward/backward discrepancy, despite endpoint error sqrt(13)=3.60555.
Thus zero motion can be valid, or ambiguous; neither zero nor this consistency
rule alone establishes availability/confidence. A separate iLK NaN probe produces
100% nonfinite output, confirming that the backend is not an availability-mask
implementation.

The public PIV Challenge B1 vortex pair comes through `skimage.data.vortex`,
resized to 128x128. On the same 16126/16384 in-bounds warped pixels
(98.43% coverage), iLK reduces mean absolute photometric residual from 0.0638778
to 0.0470578. The whole-image unwarped residual 0.06362 is retained separately
and is not the common-support comparator. That loader supplies no displacement ground truth, so this is not an
endpoint-accuracy or confidence acceptance. Hashes of both original scalar arrays
are in the record. The original source is pinned by scikit-image's data registry
at GitLab revision `2cdc5ce89b334d28f06a58c9f0ca21aa6992a5ba`.

Moving-image runs cost about 75–147 ms per pair at only 128x128; a full-size
60-fps claim is unsupported. Result fields occupy 131072 bytes; Python traced
peaks around 1.9–2.1 MB and process RSS are observations, not admitted native
working bounds. Defer production until pyramids, masks, texture/occlusion validity,
confidence meaning and enforceable state/result budgets are explicit. Translation
accuracy alone is insufficient to offer a reliable consumer motion field.
Video decoding, application tracking and neural runtimes remain outside scope.

## Evidence and provenance

- [Restoration results](../benchmarks/restoration-research-2026-12-07.json)
- [Line/circle results](../benchmarks/hough-research-2026-12-07.json)
- [Motion results](../benchmarks/flow-research-2026-12-07.json)
- [scikit-image restoration API](https://scikit-image.org/docs/stable/api/skimage.restoration.html)
- [scikit-image Hough API](https://scikit-image.org/docs/stable/api/skimage.transform.html)
- [scikit-image registration API](https://scikit-image.org/docs/stable/api/skimage.registration.html)
- [Public data provenance and NASA public-domain note](https://scikit-image.org/docs/stable/api/skimage.data.html)

The NASA source RGB array SHA-256 is
`a8c429c18afa7b0fd5673e598d73a21225d94c864a71bbb3885126fdecb41071`.
The two original PIV scalar-array hashes are
`b4e79dea2ca2d7025544da065b6fbb3fc715981647c749ff9c045356ab9556e4` and
`4d64044e1e95ea561276fb93c1d4c23936d9d5f79e1c832dc275e432844f59a5`.
These identify decoded arrays; they are not file-download hashes. The report does
not assert new redistribution rights for the PIV sequence or bundle its data.

## Independent evidence review

An authorized review agent, unfamiliar with this implementation task, checked
the generators, records, hashes and report. This is agent review under the same
operator, not human or independent-organization acceptance. Four findings were
corrected: common support for flow residuals, matching interior RL baselines,
measurement scope labels and the additional radius weighting of circle peaks.
Untimed replay preserves every previously retained endpoint/output-quality
metric and supplies the added controls. Original timing rounds are retained;
no new timings were taken during concurrent compiler qualification.
