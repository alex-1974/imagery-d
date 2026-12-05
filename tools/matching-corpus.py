#!/usr/bin/env python3
"""Independent, deterministic local-copy corpus (pixels stay outside the package)."""
import argparse
import hashlib
import io
import json
import math
from pathlib import Path
import tarfile

import numpy as np
from PIL import Image, ImageFilter, features, __version__ as pillow_version

SCALES = [.25, .5, .75, 1, 1.5, 2]
AREAS = [.25, .5, .75, 1]
SEED = 257258


def sha(data):
    return hashlib.sha256(data).hexdigest()


def synthetic(i):
    # Independent families: random smooth texture + rectangles at several scales.
    rng = np.random.default_rng(SEED + i)
    image = Image.fromarray(rng.integers(0, 256, (96, 128), dtype=np.uint8))
    image = image.resize((384, 288), Image.Resampling.BICUBIC)
    from PIL import ImageDraw
    draw = ImageDraw.Draw(image)
    for _ in range(90):
        x, y = rng.integers(0, 360), rng.integers(0, 264)
        w, h = rng.integers(4, 25, 2)
        draw.rectangle((int(x), int(y), int(x+w), int(y+h)), fill=int(rng.integers(0, 256)))
    return image


def edit(image, scale, area, variant, anchor):
    w, h = image.size
    rw, rh = max(1, round(w*scale)), max(1, round(h*scale))
    cw, ch = max(1, round(rw*math.sqrt(area))), max(1, round(rh*math.sqrt(area)))
    x, y = round((rw-cw)*anchor[0]), round((rh-ch)*anchor[1])
    # Pixel centers at integers: PIL resize maps (u+.5)*w/rw-.5.
    sx, sy = w/rw, h/rh
    sharpen = lambda im: im.filter(ImageFilter.UnsharpMask(radius=1, percent=100, threshold=0))
    if variant == 3:  # crop -> resize -> sharpen; exact mapping composed separately
        ow, oh = max(1, round(w*math.sqrt(area))), max(1, round(h*math.sqrt(area)))
        ox, oy = round((w-ow)*anchor[0]), round((h-oh)*anchor[1])
        image = image.crop((ox, oy, ox+ow, oy+oh)).resize((cw, ch), Image.Resampling.LANCZOS)
        image = sharpen(image)
        sx, sy = ow/cw, oh/ch
        tx, ty = ox+(sx-1)/2, oy+(sy-1)/2
    else:
        if variant == 5:
            image = sharpen(image)
        image = image.resize((rw, rh), Image.Resampling.LANCZOS)
        if variant in (1, 2):
            image = sharpen(image)
        image = image.crop((x, y, x+cw, y+ch))
        tx, ty = (x+.5)*sx-.5, (y+.5)*sy-.5
    if variant in (2, 4):
        buf = io.BytesIO()
        image.save(buf, format='JPEG', quality=85, subsampling=0, optimize=False)
        image = Image.open(io.BytesIO(buf.getvalue())).convert('L')
    return image, [sx, sy, tx, ty]


def generate(args):
    args.output.mkdir(parents=True, exist_ok=True)
    families = []
    if args.copydays:
        # Never extract archive paths. Reading named regular members prevents traversal.
        with tarfile.open(args.copydays) as archive:
            for entry in sorted(archive.getmembers(), key=lambda e: e.name):
                if entry.isfile() and entry.name.lower().endswith('.jpg'):
                    data = archive.extractfile(entry).read()
                    name = Path(entry.name).stem
                    image = Image.open(io.BytesIO(data)).convert('L')
                    image.thumbnail((512, 512), Image.Resampling.LANCZOS)
                    families.append((name, image, sha(data)))
        if len(families) < 100:
            raise ValueError('full corpus requires at least 100 original families')
        families = families[:100]
    else:
        families = [(f'synthetic-{i:03}', synthetic(i), None) for i in range(12)]
    records, sources = [], []

    def store(image, key):
        path = args.output / (key+'.gray')
        pixels = image.tobytes()
        path.write_bytes(pixels)
        return dict(path=path.name, width=image.width, height=image.height, sha256=sha(pixels))

    # Calibration is a disjoint prefix. No random query-level leakage.
    for i, (family, image, checksum) in enumerate(families):
        split = 'calibration' if i < max(4, len(families)//5) else 'holdout'
        original = dict(id=family, family=family, split=split, source_sha256=checksum,
                        **store(image, family))
        sources.append(original)
        for si, scale in enumerate(SCALES):
            for ai, area in enumerate(AREAS):
                variant = (si+ai+i) % 6
                anchor = [(0, 0), (.5, .5), (1, 1)][(si+ai+i) % 3]
                query, transform = edit(image, scale, area, variant, anchor)
                key = f'{family}-s{si}-a{ai}'
                records.append(dict(id=key, family=family, split=split, scale=scale,
                    area=area, variant=variant, anchor=anchor, transform=transform,
                    **store(query, key)))
    # Explicit abstention controls, never counted as positive photo recall.
    controls = []
    for name, image in [('flat', Image.new('L', (128, 128), 127)),
                        ('tiny', Image.new('L', (8, 8), 0)),
                        ('repeated', Image.fromarray(((np.indices((128,128)).sum(0)//8)%2*255).astype('uint8'))),
                        ('unrelated', synthetic(10000)),
                        ('rotated', families[0][1].transpose(Image.Transpose.ROTATE_90))]:
        controls.append(dict(id=name, family=None, **store(image, 'control-'+name)))
    manifest = dict(schema=1, seed=SEED, kind='copydays' if args.copydays else 'synthetic-ci',
        source_url='https://thoth.inrialpes.fr/~jegou/data.php.html' if args.copydays else None,
        archive_sha256=sha(args.copydays.read_bytes()) if args.copydays else None,
        rights='INRIA copyright; evaluation download only; bulk images not redistributed' if args.copydays
               else 'Procedural fixtures generated by imagery-d MIT tooling',
        pillow=pillow_version, jpeg=features.version_codec('jpg'), numpy=np.__version__,
        recipe='pillow-L-Lanczos-unsharp1-100-jpeg85-v1',
        variants=['resize-crop', 'resize-sharpen-crop', 'resize-sharpen-crop-jpeg85',
                  'crop-resize-sharpen', 'resize-crop-jpeg85', 'sharpen-resize-crop'],
        coordinate='integer pixel centers; footprint edges at -.5 and extent-.5',
        originals=sources, queries=records, controls=controls,
        negative_pairs=len(records)*(len(sources)-1),
        duplicate_control='consumer adds identical original under second ID; must report ambiguity')
    manifest_path = args.output/'manifest.json'
    manifest_path.write_text(json.dumps(manifest, indent=2)+'\n')
    print(json.dumps(dict(manifest=str(manifest_path), originals=len(sources), queries=len(records),
                         negative_pairs=manifest['negative_pairs'], sha256=sha(manifest_path.read_bytes()))))


def validate(path, expected=None):
    data = json.loads(path.read_text())
    for item in data['originals']+data['queries']+data['controls']:
        pixels = (path.parent/item['path']).read_bytes()
        assert len(pixels) == item['width']*item['height']
        assert sha(pixels) == item['sha256']
    families = {s['family']: s['split'] for s in data['originals']}
    assert len({s['sha256'] for s in data['originals']}) == len(data['originals']), 'duplicate original pixels'
    assert all(families[q['family']] == q['split'] for q in data['queries'])
    assert data['negative_pairs'] == len(data['queries'])*(len(data['originals'])-1)
    if expected:
        canonical = json.loads(expected.read_text())
        # libjpeg-turbo's 6b and 8 compatibility ABIs report different codec tags.
        # Both builds are qualified only when EVERY pixel checksum, mapping,
        # recipe, family, split and control remains identical. Keep each runtime
        # tag in its own receipt; this does not excuse a single changed pixel.
        observed_tag, canonical_tag = data.get('jpeg'), canonical.get('jpeg')
        observed_values = {k:v for k,v in data.items() if k != 'jpeg'}
        canonical_values = {k:v for k,v in canonical.items() if k != 'jpeg'}
        assert observed_values == canonical_values, 'canonical corpus values/pixel checksums differ'
        print('canonical pixel/mapping identity; codec ABI', observed_tag, '(recorded', canonical_tag, ')')
    print('validated', path)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--copydays', type=Path)
    parser.add_argument('--validate', type=Path)
    parser.add_argument('--expected', type=Path, help='require canonical values and every pixel checksum')
    options = parser.parse_args()
    if options.validate:
        validate(options.validate, options.expected)
    else:
        if not options.output:
            parser.error('--output is required')
        generate(options)
