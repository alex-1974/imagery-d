#!/usr/bin/env python3
"""GEOS distance/ring-validity controls for the optional published geo-d adapter."""
import argparse,json,subprocess,tempfile
from pathlib import Path
import numpy as np
import shapely
from shapely import LineString,LinearRing,Point
import importlib.util
_spec=importlib.util.spec_from_file_location('grid_controls',Path(__file__).with_name('verify-contours.py'))
_module=importlib.util.module_from_spec(_spec);_spec.loader.exec_module(_module)
cases=_module.cases

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args()
 requests=[]
 for i,q in enumerate(cases()):
  if True:
   for tolerance in (0.,.25,.8,4.):requests.append(q|dict(tolerance=tolerance))
 with tempfile.TemporaryDirectory() as tmp:
  f=Path(tmp)/'cases.json';f.write_text(json.dumps(requests));results=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(f)],text=True))
 maximum=0.;invalid=0;reduced=0
 for q,r in zip(requests,results,strict=True):
  assert 'error' not in r,(q,r)
  assert len(r['paths'])==len(r['original']['paths'])
  for p,o in zip(r['paths'],r['original']['paths'],strict=True):
   assert p['label']==o['label'] and p['parent']==o['parent'] and p['closed']==o['closed'] and p['hole']==o['hole']
   assert p['sourceArea']==o['area'] and p['sourceLength']==o['length']
   a,b=p['vertices'],o['vertices'];assert a[0]==b[0] and a[-1]==b[-1] and len(a)<=len(b)
   start=0
   for v in a:
    while start<len(b) and v!=b[start]:start+=1
    assert start<len(b),(q,p,o);start+=1
   curve=LineString(a);distance=max(curve.distance(Point(v)) for v in b);maximum=max(maximum,distance)
   assert distance<=q['tolerance']+2e-13,(q,p,o,distance)
   assert abs(curve.length-p['length'])<=2e-12
   ring=LinearRing(a);valid=ring.is_simple and ring.is_valid
   assert (p['validity']=='valid')==valid,(q,p,shapely.is_valid_reason(ring))
   invalid+=not valid;reduced+=len(a)<len(b)
 report=dict(cases=len(requests),max_source_vertex_distance=maximum,gate='each source vertex distance <= supplied tolerance + 2e-13 pixels; ordered subset, closure/provenance, Euclidean length and individual ring validity',invalid_rings_explicit=invalid,reduced_paths=reduced,shapely=shapely.__version__,geos=shapely.geos_version_string,limitation='no full polygon, cross-path or label-mesh topology guarantee; no general polygon validator called')
 print(json.dumps(report,indent=2))
 if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
