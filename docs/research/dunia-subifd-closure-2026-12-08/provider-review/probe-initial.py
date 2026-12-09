#!/usr/bin/env python3
"""Independent 32-fixture raw metadata probe; no child IFD data is present.
Usage: python3 probe.py /absolute/path/to/metadata-probe result-label
"""
import hashlib,json,pathlib,struct,subprocess,sys
P=pathlib.Path(__file__).resolve().parent;F=P/'fixtures';F.mkdir(exist_ok=True)
requests=[];expected={}
for big in [False,True]:
    for little in [False,True]:
        maxcount=(2**64-1) if big else (2**32-1)
        variants=[('absent',[]),('present-zero',[(4,0,0)]),('self',[(4,1,16 if big else 8)]),
                  ('unbacked-two',[(4,2,0)]),('duplicate-zero-first',[(4,0,0),(4,3,0)]),
                  ('duplicate-three-first',[(4,3,0),(4,0,0)]),('invalid-type',[(0,1,0)]),
                  ('max-raw-count',[(4,maxcount,0)])]
        for name,subfields in variants:
            name=f'{"big" if big else "classic"}-{"le" if little else "be"}-{name}'
            endian='<' if little else '>';pack=lambda fmt,*v:struct.pack(endian+fmt,*v)
            tags=[(256,4,1,2),(257,4,1,2),(258,3,1,8),(259,3,1,1),(262,3,1,1),
                  (273,4,1,0),(277,3,1,1),(278,4,1,2),(279,4,1,4),(284,3,1,1)]
            tags += [(330,typ,count,value) for typ,count,value in subfields];tags.sort(key=lambda t:t[0])
            start=16 if big else 8;countfmt='Q' if big else 'H';stride=20 if big else 12;inline=8 if big else 4
            pixelpos=start+struct.calcsize(endian+countfmt)+len(tags)*stride+inline
            blob=(b'II' if little else b'MM')+(pack('HHHQ',43,8,0,16) if big else pack('HI',42,8))
            blob+=pack(countfmt,len(tags))
            for tag,typ,count,value in tags:
                if tag==273:value=pixelpos
                raw=pack('H' if typ==3 else 'Q' if big else 'I',value).ljust(inline,b'\0')
                blob+=pack('HHQ' if big else 'HHI',tag,typ,count)+raw
            blob+=pack('Q' if big else 'I',0)+bytes([7,11,13,17])
            path=F/(name+'.tif');path.write_bytes(blob)
            requests.append({'name':name,'path':str(path)})
            expected[name]={'presence':bool(subfields),'count':subfields[0][1] if subfields else 0}
(P/'requests.json').write_text(json.dumps(requests,indent=2)+'\n');(P/'expected.json').write_text(json.dumps(expected,indent=2)+'\n')
r=subprocess.run([sys.argv[1],str(P/'requests.json')],capture_output=True,text=True,timeout=20)
(P/(sys.argv[2]+'.stdout')).write_text(r.stdout);(P/(sys.argv[2]+'.stderr')).write_text(r.stderr)
assert r.returncode==0,(r.returncode,r.stderr)
data=json.loads(r.stdout);assert len(data)==32
for item in data:
    e=expected[item['name']]
    for presence,count in [('hasSubIfds','subIfdCount'),('planHasSubIfds','planSubIfdCount'),('decodedHasSubIfds','decodedSubIfdCount')]:
        assert item[presence]==e['presence'] and item[count]==e['count'],(item,e)
    assert item['pixels']==[7,11,13,17],item
result={'cases':32,'metadata_paths':['inspect','planRegion','decodeRegion.sourceInfo'],'all_passed':True,
        'executable':str(pathlib.Path(sys.argv[1]).resolve()),'executable_sha256':hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest()}
(P/(sys.argv[2]+'.json')).write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
