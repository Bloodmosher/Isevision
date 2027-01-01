# SPDX-FileCopyrightText: 2027 Isevision project
# SPDX-License-Identifier: MIT
# See the LICENSE file in the board project root.

from pathlib import Path
import sys,math,json,copy,hashlib
r=Path(__file__).resolve().parents[1];sys.path.insert(0,str(r/'scripts'));from sexpr import *
ref=lambda f:str(next(p[2] for p in children(f,'property') if p[1]=='Reference'))
b=parse((r/'isevision_universal.kicad_pcb').read_text());a=parse((r/'reference/before_left10.kicad_pcb').read_text());old={ref(f):f for f in children(a,'footprint')};new={ref(f):f for f in children(b,'footprint')}
assert old.keys()==new.keys()
for name,f in old.items():
 expected=copy.deepcopy(f)
 if name in ['J1','J2']:
  at=child(child(expected,'transform'),'translate');at[1]=str(round(float(at[1])-10,6))
 # Numeric serialization is normalized by KiCad.
 def norm(v):
  if isinstance(v,list):return [norm(x) for x in v]
  try:return round(float(v),6)
  except (ValueError,TypeError):return str(v)
 assert norm(expected)==norm(new[name]),name
edge=lambda t:[n for n in t if isinstance(n,list) and child(n,'layer',['layer',''])[1]=='Edge.Cuts']
assert edge(a)==edge(b)
for kind in ['segment','via']:
 def protected(t):return {child(n,'uuid')[1]:n for n in children(t,kind) if not(str(child(n,'net')[1]).startswith(('/TFP_','/AUX_')) or child(n,'net')[1] in ['MENU_BUTTON_N','GND'])}
 assert norm(list(protected(a).values()))==norm(list(protected(b).values()))
def coords(f):
 t=child(f,'transform');x,y=map(float,child(t,'translate')[1:]);ang=math.radians(float(child(t,'rotate')[1]));c,s=math.cos(ang),math.sin(ang)
 return {str(p[1]):(round(x+c*float(child(p,'at')[1])+s*float(child(p,'at')[2]),6),round(y-s*float(child(p,'at')[1])+c*float(child(p,'at')[2]),6)) for p in children(f,'pad')}
rows=[]
prior=json.loads((r/'reports/j2_mating_validation.json').read_text())['header_pin_map']
for entry in prior:
 e=entry.copy();e['x_mm']=round(e['x_mm']-10,6);name=e['header'];pad=str(e['carrier_pad']);xy=coords(new[name])[pad];assert xy==(e['x_mm'],e['y_mm'])
 net=str(child(next(p for p in children(new[name],'pad') if str(p[1])==pad),'net')[1]);assert net==e['net'];rows.append(e)
assert len(rows)==80
for f in ['isevision_universal.kicad_sch','isevision_universal-BOM.xlsx']:
 source=Path('C:/fpga/de10/a4k_video/boards/a2000_a4000_no_parallel')/f;assert source.read_bytes()==(r/f).read_bytes()
d=json.loads((r/'reports/final_drc.json').read_text());assert not d['violations'] and not d['unconnected_items'] and not d['schematic_parity']
report={'result':'PASS','header_translation_mm':[-10,0],'all_80_pad_positions_and_nets_checked':True,'header_rotations_and_spacing_preserved':True,'other_footprints_and_outline_preserved':True,'input_and_power_copper_preserved':True,'schematic_and_BOM_unchanged':True,'header_pin_map':rows}
(r/'reports/left10_validation.json').write_text(json.dumps(report,indent=2));(r/'reports/validation.json').write_text(json.dumps({k:v for k,v in report.items() if k!='header_pin_map'},indent=2))
print('PASS: 80 header positions and nets verified')
