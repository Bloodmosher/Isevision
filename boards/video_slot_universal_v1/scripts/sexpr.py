# SPDX-FileCopyrightText: 2027 Isevision project
# SPDX-License-Identifier: MIT
# See the LICENSE file in the board project root.

from pathlib import Path
import re,json
class Q(str):pass
def parse(s):
 ts=re.findall(r'"(?:\\.|[^"\\])*"|[()]|[^\s()]+',s); stack=[];root=None
 for t in ts:
  if t=='(':
   n=[]
   if stack:stack[-1].append(n)
   else:root=n
   stack.append(n)
  elif t==')':stack.pop()
  else:stack[-1].append(Q(json.loads(t)) if t.startswith('"') else t)
 return root
def dump(n,depth=0):
 if not isinstance(n,list):return json.dumps(str(n),ensure_ascii=False) if isinstance(n,Q) else str(n)
 if not any(isinstance(x,list) for x in n):return '('+' '.join(dump(x) for x in n)+')'
 return '('+'\n'+'\n'.join('  '*(depth+1)+dump(x,depth+1) for x in n)+'\n'+'  '*depth+')'
def child(n,k,default=None):return next((x for x in n if isinstance(x,list) and x and x[0]==k),default)
def children(n,k):return [x for x in n if isinstance(x,list) and x and x[0]==k]
if __name__=='__main__':
 r=Path(__file__).resolve().parents[1];b=parse((r/'a4000_dual_header.kicad_pcb').read_text())
 for f in children(b,'footprint'):
  ref=next(x[2] for x in children(f,'property') if x[1]=='Reference');print(ref,child(f,'at'),child(f,'layer'))
  print([(p[1],child(p,'net'),child(p,'at')) for p in children(f,'pad')])
