#!/usr/bin/env python3
"""Summarize measured copy matching; apply unchanged finite-corpus gates."""
import argparse
import json
import statistics
from pathlib import Path


def percentile(values, p):
    values=sorted(values)
    return values[min(len(values)-1, int((len(values)-1)*p))] if values else None


def summarize(receipt, policy):
    queries=receipt['queries']
    positives=[q for q in queries if q['family'] is not None]
    primary=[q for q in positives if q['scale']>=policy['primary_query_scale_minimum']
             and q['area']>=policy['primary_retained_area_minimum']]
    verified=[c for q in primary for c in q['candidates'] if 'corner_error' in c]
    def recall(qs,k): return sum(0<=q['true_rank']<k for q in qs)/len(qs) if qs else None
    result=dict(kind=receipt['kind'],split=receipt['split'],recipe=receipt['recipe'],
        originals=receipt['originals'],queries=len(positives),primary_queries=len(primary),
        primary_recall1=recall(primary,1),recall1=recall(positives,1),recall5=recall(positives,5),
        false_accepts=sum(q['false_accepts'] for q in queries),
        ambiguous_queries=sum(q['ambiguous'] for q in queries),
        corner_error_p95=percentile([c['corner_error'] for c in verified],.95),
        footprint_iou_median=statistics.median(c['iou'] for c in verified) if verified else None,
        cache_bytes=receipt['cache_bytes'],wall_seconds=receipt['wall_seconds'],
        original_extraction_seconds=receipt['original_extraction_seconds'],threads=receipt['threads'],
        duplicate_ids_verified=receipt['duplicate_ids_verified'],
        controls={q['id']:len(q['candidates']) for q in queries if q['family'] is None},
        strata={})
    for metric in ['extraction_seconds','pair_seconds','query_seconds','query_payload_bytes',
                   'extract_work_bytes','pair_work_bytes','comparisons']:
        values=[q[metric] for q in queries]
        result[metric]=dict(median=statistics.median(values),p95=percentile(values,.95),maximum=max(values))
    for metric in ['extraction_gc_bytes','pair_scan_gc_bytes']:
        if all(metric in q for q in queries):
            values=[q[metric] for q in queries]
            result[metric]=dict(median=statistics.median(values),p95=percentile(values,.95),maximum=max(values))
    for scale in [.25,.5,.75,1,1.5,2]:
        for area in [.25,.5,.75,1]:
            subset=[q for q in positives if q['scale']==scale and q['area']==area]
            result['strata'][f'{scale}/{area}']=dict(queries=len(subset),recall1=recall(subset,1))
    passed=(result['primary_recall1']>=policy['minimum_holdout_recall_at_1']
        and result['false_accepts']<=policy['maximum_false_accepts']
        and result['corner_error_p95'] is not None
        and result['corner_error_p95']<=policy['maximum_p95_corner_error']
        and result['footprint_iou_median']>=policy['minimum_median_footprint_iou']
        and not any(result['controls'].values()) and result['duplicate_ids_verified']==2)
    result['gate_passed']=passed
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('receipt',type=Path)
    parser.add_argument('--policy',type=Path,default=Path(__file__).resolve().parents[1]/'tests/corpus/local-matching-policy-v1.json')
    parser.add_argument('--output',type=Path)
    parser.add_argument('--require-pass',action='store_true')
    args=parser.parse_args()
    result=summarize(json.loads(args.receipt.read_text()),json.loads(args.policy.read_text()))
    content=json.dumps(result,indent=2)+'\n'
    if args.output:args.output.write_text(content)
    print(content)
    if args.require_pass and not result['gate_passed']:raise SystemExit('Frozen matching gates FAILED')
