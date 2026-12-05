#!/usr/bin/env python3
"""Pinned external candidate comparison; calibration ONLY before contract freeze."""
import argparse
import json
import time
from pathlib import Path
import cv2
import imagehash
import numpy as np
from PIL import Image


def load(root, entry):
    return np.frombuffer((root/entry['path']).read_bytes(), dtype=np.uint8).reshape(entry['height'], entry['width'])


def features(image, method):
    detector = cv2.SIFT_create(nfeatures=512) if method == 'sift' else cv2.ORB_create(nfeatures=512)
    points, descriptor = detector.detectAndCompute(image, None)
    return points, descriptor


def pair(q, o, method):
    if q[1] is None or o[1] is None or len(q[1]) < 2 or len(o[1]) < 2:
        return []
    matcher = cv2.BFMatcher(cv2.NORM_L2 if method == 'sift' else cv2.NORM_HAMMING)
    forward, reverse = matcher.knnMatch(q[1], o[1], k=2), matcher.match(o[1], q[1])
    return [m for m,n in forward if m.distance < .75*n.distance and reverse[m.trainIdx].trainIdx == m.queryIdx]


def geometry(q, o, matches, width, height):
    if len(matches) < 8:
        return None
    qp = np.array([q[0][m.queryIdx].pt for m in matches])
    op = np.array([o[0][m.trainIdx].pt for m in matches])
    best = None
    rng = np.random.default_rng(257)
    for _ in range(256):
        i, j = rng.choice(len(matches), size=2, replace=False)
        d = qp[j]-qp[i]
        if np.dot(d,d) < 16:
            continue
        s = np.dot(d,op[j]-op[i])/np.dot(d,d)
        if s < .2 or s > 5:
            continue
        t = op[i]-s*qp[i]
        residual = np.linalg.norm(s*qp+t-op, axis=1)
        good = residual <= 3
        score = (int(good.sum()), -float(np.minimum(residual,3).sum()))
        if best is None or score > best[0]:
            best = score, good, s, t
    if best is None or best[0][0] < 8:
        return None
    good = best[1]
    a,b = qp[good], op[good]
    ac,bc = a-a.mean(0), b-b.mean(0)
    s = np.sum(ac*bc)/np.sum(ac*ac)
    t = b.mean(0)-s*a.mean(0)
    residual = np.linalg.norm(s*qp+t-op, axis=1)
    good = residual <= 3
    span = np.ptp(qp[good], axis=0)/[width,height]
    if good.sum() < 8 or min(span) < .15 or np.prod(span) < .05:
        return None
    return dict(inliers=int(good.sum()), scale=float(s), tx=float(t[0]), ty=float(t[1]),
                span=span.tolist(), rms=float(np.sqrt(np.mean(residual[good]**2))))


def main(args):
    manifest = json.loads(args.manifest.read_text())
    root = args.manifest.parent
    sources = [o for o in manifest['originals'] if o['split']=='calibration']
    queries = [q for q in manifest['queries'] if q['split']=='calibration']
    results = dict(schema=1, split='calibration-only', cv2=cv2.__version__,
                   imagehash=imagehash.__version__, numpy=np.__version__, candidates={})
    for method in ['sift','orb','segmented-hash']:
        start=time.perf_counter()
        def extract(entry):
            image=load(root, entry)
            return (imagehash.crop_resistant_hash(Image.fromarray(image)) if method=='segmented-hash'
                    else features(image,method))
        originals=[extract(o) for o in sources]
        extraction=time.perf_counter()-start
        correct1=correct5=accepted=wrong=0
        details=[]
        for qi, query in enumerate(queries):
            q=extract(query)
            ranking=[]
            for oi,o in enumerate(originals):
                if method=='segmented-hash':
                    # Reference ImageMultiHash subtraction: smaller is closer.
                    score=-float(q-o)
                    verified=None
                else:
                    matches=pair(q,o,method)
                    verified=geometry(q,o,matches,query['width'],query['height'])
                    score=verified['inliers'] if verified else 0
                ranking.append((score,oi,verified))
            ranking.sort(key=lambda e:(-e[0], e[1]))
            target=next(i for i,o in enumerate(sources) if o['family']==query['family'])
            correct1 += ranking[0][1] == target and (method=='segmented-hash' or ranking[0][2] is not None)
            correct5 += any(r[1]==target and (method=='segmented-hash' or r[2] is not None) for r in ranking[:5])
            for score, oi, verified in ranking:
                if verified:
                    accepted+=1
                    wrong+=oi!=target
            details.append(dict(id=query['id'], target=target, best=ranking[0][1],
                                verified=ranking[0][2], scale=query['scale'], area=query['area']))
            if qi%100==0: print(method, qi, '/',len(queries),flush=True)
        results['candidates'][method]=dict(queries=len(queries),recall1=correct1/len(queries),
            recall5=correct5/len(queries),accepted_pairs=accepted,false_pairs=wrong,
            original_extraction_seconds=extraction,total_seconds=time.perf_counter()-start,
            details=details)
        args.output.write_text(json.dumps(results,indent=2)+'\n')
        print(method, {k:v for k,v in results['candidates'][method].items() if k!='details'},flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest',type=Path)
    parser.add_argument('--output',type=Path,required=True)
    main(parser.parse_args())
