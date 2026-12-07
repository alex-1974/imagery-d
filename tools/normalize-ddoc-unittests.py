#!/usr/bin/env python3
"""Correct derived DDox example ranges using balanced source bodies.

Keep compiler raw.json untouched. Some frontend JSON ranges include the next
function after a documented unittest; DDox otherwise publishes that function as
part of the example. No declaration/comment/content is added or filtered here.
"""
import argparse,json,re
from pathlib import Path

def tokens(text,start=0):
 i=start
 while i<len(text):
  if text.startswith('//',i):
   end=text.find('\n',i);i=len(text) if end<0 else end;continue
  if text.startswith('/*',i):
   end=text.find('*/',i+2)
   if end<0:raise ValueError('unclosed block comment')
   i=end+2;continue
  if text.startswith('/+',i):
   depth=1;i+=2
   while i<len(text) and depth:
    if text.startswith('/+',i):depth+=1;i+=2
    elif text.startswith('+/',i):depth-=1;i+=2
    else:i+=1
   if depth:raise ValueError('unclosed nested comment')
   continue
  if text.startswith('q"',i):raise ValueError('quoted token string needs explicit lexer support')
  raw=text.startswith('r"',i)
  if raw:i+=1
  if text[i] in ('"',"'",'`'):
   quote=text[i];i+=1
   while i<len(text):
    if text[i]=='\\' and quote!='`' and not raw:i+=2
    elif text[i]==quote:i+=1;break
    else:i+=1
   else:raise ValueError('unclosed string')
   continue
  match=re.match(r'[A-Za-z_]\w*',text[i:])
  if match:
   word=match.group();yield i,word;i+=len(word)
  else:
   if not text[i].isspace():yield i,text[i]
   i+=1

def body_end(text,line,anchor_char=None):
 start=sum(len(s) for s in text.splitlines(True)[:line-1]);words=iter(tokens(text,start))
 for offset,word in words:
  if word=='unittest':
   if text.count('\n',0,offset)+1!=line or (anchor_char is not None and offset-text.rfind('\n',0,offset)!=anchor_char):raise ValueError('stale unittest source anchor')
   break
 else:raise ValueError('missing unittest token')
 for _,word in words:
  if word=='{':break
  if word==';':raise ValueError('unittest without body')
 else:raise ValueError('missing unittest body')
 depth=1
 for offset,word in words:
  if word=='{':depth+=1
  elif word=='}':
   depth-=1
   if not depth:
    end=text.find('\n',offset)
    if text[offset+1:len(text) if end<0 else end].strip():raise ValueError('DDox requires the unittest closing brace to end its source line')
    return text.count('\n',0,offset)+1,offset-text.rfind('\n',0,offset)
 raise ValueError('unclosed unittest body')

def normalize(document,root):
 changes=[]
 for module in document:
  text=None
  def walk(node):
   nonlocal text
   if not isinstance(node,dict):return
   if node.get('name','').startswith('__unittest') and node.get('comment','').strip():
    if text is None:text=(root/module['file']).read_text()
    end,char=body_end(text,node['line'],node.get('char'))
    if end!=node.get('endline') or char!=node.get('endchar'):
     changes.append(dict(file=module['file'],line=node['line'],compiler_endline=node.get('endline'),balanced_endline=end))
     node['endline']=end;node['endchar']=char
   for value in node.values():
    if isinstance(value,list):
     for child in value:walk(child)
  walk(module)
 return changes

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('input',type=Path);p.add_argument('output',type=Path);p.add_argument('--root',type=Path,default=Path('.'));p.add_argument('--report',type=Path);a=p.parse_args()
 document=json.loads(a.input.read_text());changes=normalize(document,a.root)
 a.output.write_text(json.dumps(document,indent=2)+'\n')
 if a.report:a.report.write_text(json.dumps(changes,indent=2)+'\n')
 print(f'DDOC_BALANCED_EXAMPLES=PASS; corrected_ranges={len(changes)}')
if __name__=='__main__':main()
