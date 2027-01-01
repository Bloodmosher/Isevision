# SPDX-FileCopyrightText: 2027 Isevision project
# SPDX-License-Identifier: MIT
# See the LICENSE file in the board project root.

from pathlib import Path
import sys,math,json,hashlib,csv
r=Path(__file__).resolve().parents[1];sys.path.insert(0,str(r/'scripts'));from sexpr import *
source=Path('C:/fpga/de10/a4k_video/boards/a2000_a4000_no_parallel')
prototype=Path('C:/fpga/de10/a4k_video/boards/prototype/A4000-VideoSlot-Adapter/videoslotadapter.kicad_pcb')
ref=lambda f:next((str(p[2]) for p in children(f,'property') if p[1]=='Reference'),next((str(p[2]) for p in children(f,'fp_text') if p[1]=='reference'),'?'))
def parts(b):return {ref(f):f for f in children(b,'footprint')+children(b,'module')}
def coords(f):
 t=child(f,'transform');a=child(f,'at')
 a=child(t,'translate')[1:]+child(t,'rotate')[1:] if t else a[1:]
 x,y,rot=map(float,a);c=math.cos(math.radians(rot));s=math.sin(math.radians(rot));out={}
 for p in children(f,'pad'):
  px,py=map(float,child(p,'at')[1:3]);out[str(p[1])]=(round(x+c*px+s*py,6),round(y-s*px+c*py,6))
 return out
def pm(f):return {str(p[1]):str(child(p,'net',['net','NC'])[-1]) for p in children(f,'pad')}
b=parse((r/'isevision_universal.kicad_pcb').read_text());fs=parts(b)
a=parse((r/'reference/before_j2_fix.kicad_pcb').read_text());af=parts(a)
# Connector reference renamed only; preserve its physical baseline.
f=af.pop('JButton1')
next(p for p in children(f,'property') if p[1]=='Reference')[2]=Q('J3')
af['J3']=f
# Independent DE10 physical model from the supplied Terasic top-view diagram.
# GPIO1 physical 1 is left/upper; GPIO0 physical 1 is right/lower in carrier view.
# These absolute points do not depend on the carrier pad numbers or rotations.
def module_points(name):
 out={}
 for pin in range(1,41):
  col=(pin-1)//2
  if name=='J1':xy=(141.74+col*2.54,97.5 if pin%2 else 100.04)
  else:xy=(190-col*2.54,36.54 if pin%2 else 34)
  out[pin]=tuple(round(v,6) for v in xy)
 return out
def mating(f,name):
 c=coords(f);m=module_points(name);out={}
 for pad,xy in c.items():
  match=[p for p,v in m.items() if math.dist(xy,v)<.00001]
  assert len(match)==1,(name,pad,xy)
  out[pad]=match[0]
 assert len(set(out.values()))==40
 return out
maps=[]
for name in ['J1','J2']:
 c=coords(fs[name]);assert set(c.values())==set(coords(af[name]).values())
 assert pm(fs[name])==pm(af[name])
 assert child(fs[name],'layer')[1]=='F.Cu'
 m=mating(fs[name],name);nets=pm(fs[name])
 for pad,physical in m.items():
  net=nets[pad]
  if physical in [12,30]:assert net=='GND',(name,pad,physical,net)
  if physical in [11,29]:assert net.startswith('unconnected-'),(name,pad,physical,net)
  if net=='GND':assert physical in [12,30]
  idx=physical-1 if physical<=10 else physical-3 if physical<=28 else physical-5
  meaning='5V' if physical==11 else 'GND' if physical in [12,30] else '3V3' if physical==29 else 'GPIO_'+('1' if name=='J1' else '0')+'['+str(idx)+']'
  maps.append(dict(header=name,carrier_pad=int(pad),de10_physical_pin=physical,gpio=meaning,net=net,x_mm=c[pad][0],y_mm=c[pad][1]))
assert mating(fs['J2'],'J2')['9']==10 and pm(fs['J2'])['9']=='MENU_BUTTON_N'
# Regression: the prior erroneous J2 must fail the module power/ground check.
oldmate=mating(af['J2'],'J2')
assert {oldmate[p] for p,n in pm(af['J2']).items() if n=='GND'}=={11,29}
for name,f in af.items():
 if name!='J2':assert f==fs[name],name
pb=parts(parse(prototype.read_text()));pc=coords(pb['JHeader1']);cc=coords(fs['J1'])
assert len({(round(cc[p][0]-pc[p][0],6),round(cc[p][1]-pc[p][1],6)) for p in cc})==1
def protected(tree):return {str(child(n,'uuid')[1]):n for n in tree if isinstance(n,list) and n[0] in ['segment','via'] and str(child(n,'net')[1])!='MENU_BUTTON_N'}
cur,prev=protected(b),protected(a);assert cur.keys()==prev.keys()
for uid,n in prev.items():
 assert n[0]==cur[uid][0] and child(n,'net')==child(cur[uid],'net')
 for key in ['start','end','width'] if n[0]=='segment' else ['at','size','drill']:
  assert all(abs(float(x)-float(y))<.00001 for x,y in zip(child(n,key)[1:],child(cur[uid],key)[1:])),uid
edge=lambda tree:[n for n in tree if isinstance(n,list) and child(n,'layer',['layer',''])[1]=='Edge.Cuts']
assert edge(a)==edge(b)
for sig,slot,inp,out,h in json.loads((r/'reports/retained_connections.json').read_text()):
 assert pm(fs['J1'])[h]==pm(fs['U2'])[out]=='/AUX_'+sig
 assert pm(fs['JVideoSlot1'])[slot]==pm(fs['U2'])[inp]=='/AMIGA_'+sig
d=json.loads((r/'reports/final_drc.json').read_text());assert not d['violations'] and not d['unconnected_items'] and not d['schematic_parity']
report=dict(result='PASS',physical_model='DE10 opposite GPIO0/GPIO1 orientations from user-supplied Terasic diagram',all_80_mating_positions_checked=True,power_pins_unconnected=True,ground_pins_match_module=True,old_J2_power_short_detected=True,J1_unchanged=True,all_other_components_unchanged=True,all_non_menu_copper_preserved=len(prev),outline_unchanged=True,hole_positions_unchanged=True,menu=dict(carrier='J2.9',module='GPIO0 physical 10',gpio='GPIO_0[9]',fpga='PIN_AH3'),header_pin_map=maps)
for name in ['j2_mating_validation.json','header_orientation_validation.json','j1_aux_validation.json']:(r/'reports'/name).write_text(json.dumps(report,indent=2))
(r/'reports/validation.json').write_text(json.dumps({k:v for k,v in report.items() if k!='header_pin_map'},indent=2))
print('PASS: 80 mating positions; both supply pairs NC; both GND pairs correct; menu reaches AH3; J1 and all non-menu copper preserved; old J2 fault detected')
