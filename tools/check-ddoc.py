#!/usr/bin/env python3
"""Audit compiler-produced, unfiltered JSON and the rendered public Ddoc surface."""
import argparse
import bisect
import collections
from html import unescape
import json
from pathlib import Path
import re
import sys

IGNORED_KINDS = {'import', 'generated function', 'shared static constructor'}


def source_visibility(text):
    """Recover protection labels/blocks omitted in uninstantiated template JSON.

    Skip strings and nested D comments so examples and diagnostics cannot alter
    the source protection state. This supplements, rather than parses, the AST.
    """
    token = re.compile(r'[A-Za-z_]\w*|[^\s]')
    items = []
    i = 0
    while i < len(text):
        if text.startswith('//', i):
            end = text.find('\n', i)
            i = len(text) if end < 0 else end
            continue
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            i = len(text) if end < 0 else end + 2
            continue
        if text.startswith('/+', i):
            depth = 1
            i += 2
            while i < len(text) and depth:
                if text.startswith('/+', i): depth += 1; i += 2
                elif text.startswith('+/', i): depth -= 1; i += 2
                else: i += 1
            continue
        if text[i] in ('"', "'", '`'):
            quote = text[i]
            i += 1
            while i < len(text):
                if text[i] == '\\' and quote != '`': i += 2
                elif text[i] == quote: i += 1; break
                else: i += 1
            continue
        match = token.match(text, i)
        if match:
            items.append((i, match.group()))
            i = match.end()
        else:
            i += 1
    stack = ['public']
    offsets, protection = [], []
    aggregate = False
    names = {'public', 'private', 'package', 'protected', 'export'}
    for index, (offset, word) in enumerate(items):
        offsets.append(offset)
        protection.append(stack[-1])
        after = items[index + 1][1] if index + 1 < len(items) else ''
        before = items[index - 1][1] if index else ''
        if word in names and after == ':':
            stack[-1] = 'public' if word == 'export' else word
        elif word in {'struct', 'class', 'union', 'interface', 'enum'}:
            aggregate = True
        elif word == '{':
            stack.append(before if before in names else 'public' if aggregate else stack[-1])
            aggregate = False
        elif word == '}':
            if len(stack) > 1: stack.pop()
            aggregate = False
        elif word == ';':
            aggregate = False
    return offsets, protection


def public_symbols(module, root):
    """Flatten public declarations, preserving overloads and hiding private containers.

    DMD omits protection on uninstantiated template members. Recover explicit
    private/package/protected modifiers from their compiler-reported source
    position, rather than treating those members as public by default.
    """
    source = root / module['file']
    text = source.read_text()
    source_lines = text.splitlines(True)
    lines = text.splitlines()
    line_offsets = [0]
    for line in source_lines:
        line_offsets.append(line_offsets[-1] + len(line))
    offsets, protections = source_visibility(text)

    def walk(node, parent=''):
        kind = node['kind']
        name = node.get('name', '')
        if node.get('protection', 'public') != 'public' or kind in IGNORED_KINDS:
            return
        if name.startswith('__') or name.startswith('_sharedStatic') :
            return
        if name == '~this':
            line = lines[node.get('line', 1) - 1]
            if not re.search(r'~\s*this\s*\(', line):
                return
        if kind != 'module' and not node.get('line'):
            return
        if kind != 'module' and 'protection' not in node:
            prefix = lines[node['line'] - 1][:node.get('char', 1) - 1]
            position = line_offsets[node['line'] - 1] + node.get('char', 1) - 1
            at = bisect.bisect_right(offsets, position) - 1
            if (re.search(r'\b(private|package|protected)\b', prefix) or
                    (at >= 0 and protections[at] not in {'public', 'export'})):
                return
        qualified = f'{parent}.{name}' if parent else name
        members = node.get('members', [])
        # Function and aggregate templates have a same-name wrapper in DMD JSON.
        if kind == 'template' and len(members) == 1 and members[0].get('name') == name:
            child = dict(members[0])
            child['comment'] = node.get('comment', child.get('comment', ''))
            child['protection'] = node.get('protection', 'public')
            yield from walk(child, parent)
            return
        if kind != 'module':
            yield qualified, node
        for member in members:
            yield from walk(member, '' if kind == 'module' else qualified)

    yield from walk(module)


def audit(modules, root, site=None):
    failures = []
    rows = []
    expected_modules = {str(p.relative_to(root)) for p in (root / 'source').rglob('*.d')}
    actual_modules = {m['file'] for m in modules}
    for missing in sorted(expected_modules - actual_modules):
        failures.append(f'Module absent from compiler JSON: {missing}')
    for module in modules:
        symbols = list(public_symbols(module, root))
        count = collections.Counter()
        names = set()
        forwarded = []
        for node in module.get('members', []):
            if node['kind'] != 'import' or node.get('protection', 'public') != 'public':
                continue
            if node['name'].split('.')[0] == 'imagery':
                continue
            selected = node.get('selective', [])
            forwarded.append({'module': node['name'], 'names': selected})
            comment = module.get('comment', '')
            for name in [node['name']] + selected:
                if name not in comment:
                    failures.append(f"{module['file']}: undocumented external forward {name}")
        for name, node in symbols:
            names.add(name)
            count[node['kind']] += 1
            comment = node.get('comment', '').strip()
            label = f"{module['file']}:{node['line']}: {name}"
            if not comment:
                failures.append(f'{label}: missing Ddoc')
            if '[CHECK:' in comment:
                failures.append(f'{label}: unresolved draft claim')
            if node['kind'] in {'function', 'constructor'}:
                params = {p['name'] for p in node.get('parameters', [])}
                documented = set(re.findall(r'^\s*(\w+)\s*=', comment, re.M))
                for parameter in sorted(params - documented):
                    failures.append(f'{label}: missing Params entry for {parameter}')
                signature = node.get('type', node.get('originalType', ''))
                is_void = bool(re.search(r'\bvoid\s*\(', signature) or
                               node.get('deco', '').endswith('Zv'))
                if node['kind'] == 'function' and not is_void and 'Returns:' not in comment:
                    failures.append(f'{label}: missing Returns section')
                body = '\n'.join((root / module['file']).read_text().splitlines()[
                    node['line'] - 1:node.get('endline', node['line'])])
                if 'throw new ' in body and 'Throws:' not in comment:
                    failures.append(f'{label}: explicit throw lacks Throws section')
            # Do not enforce a word blacklist: candidate, validity and ownership
            # terms can carry essential image-domain/lifetime meaning.
            if site is not None:
                base = site / Path(*module['name'].split('.'))
                page = base / f'{name}.html'
                if node['kind'] == 'enum member':
                    page = base / f"{name.rsplit('.', 1)[0]}.html"
                if not page.is_file() or not page.stat().st_size:
                    failures.append(f'{label}: missing rendered page {page}')
        if symbols and not module.get('comment', '').strip():
            failures.append(f"{module['file']}: missing module Ddoc")
        # DMD emits documented tests as function nodes with a source-code field.
        # Count the source spelling independently of private helper tests.
        text = (root / module['file']).read_text()
        examples = len(re.findall(r'(?m)^(?:[ \t]*///[^\n]*\n)+(?:[ \t]*(?:@\w+|nothrow|pure)\s+)*[ \t]*unittest\b', text))
        if symbols and not examples:
            failures.append(f"{module['file']}: no documented public-family example")
        rows.append({'module': module['name'], 'declarations': len(symbols),
                     'symbolFamilies': len(names), 'documentedExamples': examples,
                     'kinds': dict(count), 'foreignReexports': forwarded})
    return rows, failures


def check_example_pages(site):
    """Verify important family examples attach to their published type pages."""
    families = {
        'analysis/feature_regions/Source': 'path costs',
        'analysis/cost_path/CostPath': 'Example',
        'analysis/feature_worker32/Float32FeatureWorker': 'Example',
        'analysis/hessian_lines/HessianLineParams': 'multiscale line',
        'analysis/structure_tensor/StructureTensorParams': 'ramp direction',
        'analysis/feature_requests/FeatureRequests': 'Example',
        'analysis/execution/copyRoi': 'Copy inside a validated plane borrow',
        'presentation/brightness_contrast/BrightnessContrast': 'Adjust selected color channels',
        'analysis/region_graph/RegionGraph': 'Build, query and merge',
        'analysis/color_slic/ColorSlicSegmentation': 'complete segmentation',
        'presentation/levels/Levels': 'Construct identity settings',
        'ranges/ImageSamples': 'range categories',
        'ranges/ImageRows': 'Default traversals',
        'ranges/ImageTiles': 'Default traversals',
        'raster_ops/ImageOperationLimits': 'explicit pixel and scratch budgets',
        'raster_ops/tryGaussianBlurOwned': 'Compose blur, Levels and nearest',
        'raster_ops/tryResizeNearestOwned': 'Select raw samples with UFCS',
        'threshold/tryThresholdOwned': 'Classify supplied pixels',
        'threshold/tryEstimateOtsu': 'Estimate on one domain',
        'threshold/tryAdaptiveThresholdOwned': 'Derive a local binary mask',
        'threshold/tryAdaptiveThresholdFieldOwned': 'Inspect a Gaussian threshold field',
        'contours/ContourSet': 'Compose mask rings',
        'contour_geometry/trySimplifyContoursOwned': 'Select the explicit adapter',

        'watershed/tryMarkerWatershedOwned': 'Separate touching objects',
        'mask_topology/MaskInput': 'Compose owned mask operations',
        'mask_topology/tryDistanceTransformOwned': 'Choose anisotropic physical spacing',
        'mask_topology/tryCleanMaskOwned': 'Configure size thresholds',
        'mask_topology/trySkeletonizeOwned': 'Skeleton output keeps validity',
        'mask_topology/tryReconstructMaskOwned': 'Keep marker/mask roles',
        'mask_topology/tryMaskMorphologyOwned': 'Declare a sparse cross',

        'color_ops/ColorInput': 'Compose manual correction',
        'transform/tryOrientOwned': 'Orient a borrowed raster',
        'transform/tryPrepareWarp': 'Prepare identity geometry',
        'transform/tryWarpOwned': 'Reuse geometry and scratch',
        'convolution/tryConvolveOwned': 'Convolve selected channels',
        'convolution/tryUnsharpMaskOwned': 'Compose a supplied kernel',
        'convolution/tryPrepareConvolution': 'Prepare direct and separable',
        'resize/tryResizeOwned': 'Resize with UFCS',
        'resize/tryPrepareResize': 'Prepare once',
        'resize/tryThumbnailGeometry': 'Compute contain',
        'matching/features/LocalFeatures': 'Retain a snapshot',
        'matching/pair/tryMatchLocalFeatures': 'Match an exact translated',
        'matching/sift/trySiftOwned': 'Prepare explicit limits',
    }
    failures = []
    for name, marker in families.items():
        page = site / 'imagery' / (name + '.html')
        text = page.read_text() if page.is_file() else ''
        # Overload pages nest each declaration's example under an h3;
        # standalone type examples use h2.
        if not re.search(r'<h[23]>Example</h[23]>', text) or marker not in text:
            failures.append(f'{page}: missing attached family example')
    return failures


def check_ufcs_example_pages(site, examples=None):
    """Require UFCS calls inside rendered code examples, rather than only prose."""
    if examples is None:
        examples = {
            'analysis/primitives/gaussianBlur': ['source[].gaussianBlur('],
            'analysis/primitives/medianBlur': ['source[].medianBlur('],
            'analysis/primitives/sobel': ['source[].sobel('],
            'analysis/primitives/floodFill': ['source[].floodFill('],
            'analysis/primitives/opening': ['source[].opening('],
            'analysis/primitives/tryConnectedComponents': ['mask[].tryConnectedComponents('],
            'analysis/primitives/normalizedDifferenceValid': ['first[].normalizedDifferenceValid('],
            'presentation/levels/tryLevelsOwned': ['input.view().tryLevelsOwned!ubyte('],
            'presentation/brightness_contrast/BrightnessContrast': ['source.view.tryBrightnessContrastOwned('],
            'presentation/brightness_contrast/tryMapNormalized': ['0.25.tryMapNormalized('],
            'presentation/exposure_curves/tryExposure': ['0.25.tryExposure('],
            'presentation/exposure_curves/tryCurve': ['0.25.tryCurve('],
            'presentation/luminance_stretch/tryRgbLuminanceStretchOwned': ['input.view.tryRgbLuminanceStretchOwned('],
            'analysis/rgb_histogram/tryRgbHistogram256': ['image.view().tryRgbHistogram256('],
            'analysis/rgb_histogram/tryRgbHistogramMatchingLut': ['a.tryRgbHistogramMatchingLut('],
            'analysis/rgb_histogram/tryRgbEqualizationLut': ['h.tryRgbCumulativeCounts(', 'h.tryRgbPercentile(', 'h.tryRgbEqualizationLut('],
            'analysis/colour_indices/rgbIndices': ['.rgbIndices('],
            'analysis/raster_adapters/tryReadPlane': ['input.view.tryReadPlane!ubyte('],
            'analysis/feature_regions/runFeatureView': ['engine.runFeatureView('],
            'analysis/feature_overviews/FeatureOverview': ['levels[].selectFeatureOverview('],
            'analysis/feature_overviews/resampleFeatureSource': ['input.resampleFeatureSource('],
            'analysis/region_graph/RegionGraph': ['q.tryBuildRegionGraph(', 'graph.tryMergeRegionGraph('],
            'analysis/color_slic/ColorSlicSegmentation': ['q.tryColorSlic('],
            'pyramid/overview_selection/OverviewLevel': ['levels[].trySelectOverviewLevel('],
            'pyramid/source_quality/SourceQuality': ['choices[].trySelectSourceQuality('],
            'compositing/source_over/RgbaNormalized': ['.sourceOver('],
            'mosaic/overlap_blend/tryBlendLinearSrgbOverlapOwned': ['.tryBlendLinearSrgbOverlapOwned('],
            'mosaic/decoded_tile_mosaic/DecodedRgbaTile': ['tiles[].tryMapNearestRgbaTilesOwned('],
            'mosaic/multiresolution/tryAssembleMosaicOwned': ['[source].tryAssembleMosaicOwned('],
            'ranges/tryRetainImageSamples': ['view.withImageSamples(', 'view.withImageRows(', 'view.withImageTiles(', 'image.tryRetainImageSamples(', 'image.tryRetainImageRows(', 'image.tryRetainImageTiles('],
            'ranges/tryCopyImageSamples': ['values.tryCopyImageSamples('],
            'raster_ops/tryGaussianBlurOwned': ['input.view().tryGaussianBlurOwned(', 'toned.view().tryResizeNearestOwned('],
            'raster_ops/tryResizeNearestOwned': ['input.view().tryResizeNearestOwned('],
            'threshold/tryThresholdOwned': ['input.view.tryThresholdOwned('],
            'threshold/tryEstimateOtsu': ['input.view.tryEstimateOtsu(', 'histogram[].tryEstimateOtsu('],
            'threshold/tryAdaptiveThresholdOwned': ['input.view.tryAdaptiveThresholdOwned('],
            'threshold/tryAdaptiveThresholdFieldOwned': ['input.view.tryAdaptiveThresholdFieldOwned('],
            'contours/ContourSet': ['source.view.tryMaskContoursOwned(', 'labels.view.tryLabelContoursOwned(', 'source.view.tryIsolinesOwned(', 'rings.trySimplifyContoursOwned('],
            'contour_geometry/trySimplifyContoursOwned': ['ContourSet.init.trySimplifyContoursOwned('],

            'watershed/tryMarkerWatershedOwned': ['height.view.tryMarkerWatershedOwned('],
            'mask_topology/tryDistanceTransformOwned': ['RasterView!ubyte.init.tryDistanceTransformOwned('],
            'mask_topology/tryCleanMaskOwned': ['RasterView!ubyte.init.tryCleanMaskOwned('],
            'mask_topology/trySkeletonizeOwned': ['RasterView!ubyte.init.trySkeletonizeOwned('],
            'mask_topology/tryReconstructMaskOwned': ['source.tryReconstructMaskOwned('],
            'mask_topology/tryMaskMorphologyOwned': ['RasterView!ubyte.init.tryMaskMorphologyOwned('],

            'color_ops/ColorInput': ['source.view.tryCorrectColorOwned(', 'corrected.view.tryApplyLutOwned(', 'source.view.tryApplyColorLutOwned(', 'source.view.tryPseudocolorOwned('],
            'transform/tryOrientOwned': ['RasterView!ubyte.init.tryOrientOwned('],
            'transform/tryPrepareWarp': ['request.tryPrepareWarp('],
            'transform/tryWarpOwned': ['source.view.tryWarpOwned('],
            'convolution/tryConvolveOwned': ['source.view.tryConvolveOwned('],
            'convolution/tryUnsharpMaskOwned': ['output.view.tryUnsharpMaskOwned('],
            'convolution/tryPrepareConvolution': ['kernel.tryPrepareConvolution(', 'split.tryPrepareConvolution('],
            'resize/tryResizeOwned': ['input.view.tryResizeOwned(', 'input.view.tryThumbnailOwned(', 'input.view.tryGenerateOverviews('],
            'resize/tryPrepareResize': ['request.tryPrepareResize('],
            'resize/tryThumbnailGeometry': ['.tryThumbnailGeometry('],
            'matching/features/LocalFeatures': ['point[].tryLocalFeaturesOwned('],
            'matching/pair/tryMatchLocalFeatures': ['query.tryMatchLocalFeatures('],
            'matching/sift/trySiftOwned': ['RasterView!ubyte.init.trySiftOwned('],
        }
    failures = []
    for name, calls in examples.items():
        page = site / 'imagery' / (name + '.html')
        text = page.read_text() if page.is_file() else ''
        blocks = re.findall(r'<pre\b[^>]*>(.*?)</pre>', text, re.S)
        code = '\n'.join(re.sub(r'\s+', '', unescape(re.sub(r'<[^>]+>', '', b)))
                         for b in blocks)
        for call in calls:
            if not re.search(r'<h[23]>Example</h[23]>', text) or call not in code:
                failures.append(f'{page}: missing rendered UFCS example {call}')
    return failures


def check_example_boundaries(site):
    """Reject unbalanced example bodies, including leaked following declarations."""
    import importlib.util
    spec = importlib.util.spec_from_file_location('ddoc_source_ranges', Path(__file__).with_name('normalize-ddoc-unittests.py'))
    lexer = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(lexer)
    failures = []
    for page in [site / 'imagery.html', *sorted((site / 'imagery').rglob('*.html'))]:
        if not page.exists():
            continue
        for number, block in enumerate(re.findall(r'<pre\b[^>]*class="code"[^>]*>(.*?)</pre>', page.read_text(), re.DOTALL), 1):
            code = unescape(re.sub(r'<[^>]+>', '', block))
            depth = 0
            try:
                for _, token in lexer.tokens(code):
                    if token == '{': depth += 1
                    elif token == '}':
                        depth -= 1
                        if depth < 0: break
                if depth != 0:
                    failures.append(f'{page}: unbalanced rendered example {number}')
            except ValueError as error:
                failures.append(f'{page}: unsupported rendered example {number}: {error}')
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('json', type=Path)
    parser.add_argument('--root', type=Path, default=Path('.'))
    parser.add_argument('--site', type=Path)
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    rows, failures = audit(json.loads(args.json.read_text()), args.root, args.site)
    if args.site:
        failures.extend(check_example_pages(args.site))
        failures.extend(check_ufcs_example_pages(args.site))
        failures.extend(check_example_boundaries(args.site))
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps({'modules': rows, 'failures': failures}, indent=2) + '\n')
    for row in rows:
        print(f"{row['module']}: {row['declarations']} public declarations, "
              f"{row['documentedExamples']} documented examples")
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f"DDOC_AUDIT={'FAIL' if failures else 'PASS'}: "
          f"{sum(r['declarations'] for r in rows)} declarations, {len(failures)} failures")
    return bool(failures)


if __name__ == '__main__':
    sys.exit(main())
