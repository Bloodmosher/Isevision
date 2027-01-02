# Copyright (c) 2027 Isevision project
# SPDX-License-Identifier: MIT
# Author and contributors: Bloodmosher
# See LICENSE, AUTHORS.md and CONTRIBUTORS.md in the project root.

# A4K automatic video boot. Requires the matching FPGA Manager GPI signature.
# Clear readiness before configuring: never inherit a previous run's permission.
mw.l 0xFF706010 0 1;
if fatload mmc 0:1 $fpgadata soc_system.rbf; then
 if fpga load 0 $fpgadata $filesize; then
  if itest.l *0xFF706014 == 0x41344b56; then
   if mw.l $fpgaintf ${fpgaintf_handoff} 1 && go $fpga2sdram_apply && mw.l $fpga2sdram ${fpga2sdram_handoff} 1 && mw.l $axibridge ${axibridge_handoff} 1 && mw.l $l3remap ${l3remap_handoff} 1; then
    if itest.l ${fpga2sdram_handoff} != 0 && itest.l *${fpgaintf} == ${fpgaintf_handoff} && itest.l *${fpga2sdram} == ${fpga2sdram_handoff} && itest.l *${axibridge} == ${axibridge_handoff}; then
     echo A4K DDR enabled - starting video and settings service;
     # Resident bare-metal U-Boot service. No Linux, autoboot, or auto-load.
# GPO bit0 remains DDR ready. bit2=service ready, bit3=ACK, bits7:4=result,
# bits15:8=settings low byte, bit17=settings bit8; bit18=v3 capability. GPI command bits9:8: 1=load, 2=save; bits7:0=settings low byte; bit10=settings bit8.
# Buffers below the script/RBF area and far below framebuffer 0x30000000.
mw.l 0xFF706010 2d0005 1;
while true; do
 setexpr.l a4req *0xFF706014;
 setexpr a4sig ${a4req} / 10000;
 setexpr a4cmd ${a4req} '&' 300;
 setexpr.l a4stable *0xFF706014;
 # Experimental Isevision_framebuffer trace service. Capability bit19, stream ACK bit20.
 if itest.l ${a4req} == a44c0000 && itest.l ${a4stable} == a44c0000; then
  setenv opseq 0;
  setenv opcount 0;
  setenv opptr 01001000;
  setenv opresult 1;
  mw.l 0xFF706010 3d0005 1;
  while itest.l ${opcount} != 1020 && itest.l ${opresult} == 1; do
   setexpr optarget ${opseq} '|' d300;
   setenv opwait 0;
   setenv opgot 0;
   while itest.l ${opgot} == 0 && itest.l ${opwait} != 100000; do
    setexpr.l opword *0xFF706014;
    setexpr optag ${opword} '&' ffff;
    setexpr.l opstable *0xFF706014;
    if itest.l ${optag} == ${optarget} && itest.l ${opword} == ${opstable}; then
     setenv opgot 1;
    else
     setexpr opwait ${opwait} + 1;
    fi;
   done;
   if itest.l ${opgot} == 1; then
    setexpr opdata ${opword} / 10000;
    mw.w ${opptr} ${opdata} 1;
    setexpr opptr ${opptr} + 2;
    setexpr opcount ${opcount} + 1;
    setexpr opack ${opseq} '*' 100000;
    setexpr opack ${opack} '|' 2d0005;
    mw.l 0xFF706010 ${opack} 1;
    setexpr opseq ${opseq} '^' 1;
   else
    setenv opresult 8;
   fi;
  done;
  if itest.l ${opresult} == 1; then
   setenv opwait 0;
   setexpr.l opword *0xFF706014;
   while itest.l ${opword} != a44c0001 && itest.l ${opwait} != 100000; do
    setexpr.l opword *0xFF706014;
    setexpr opwait ${opwait} + 1;
   done;
   setenv opresult 4;
   setenv opversionok 0;
   if itest.l *0x01001004 == 1 || itest.l *0x01001004 == 2; then setenv opversionok 1; fi;
   if itest.l ${opword} == a44c0001 && itest.l *0x01001000 == 4f505354 && itest.l ${opversionok} == 1 && itest.l *0x01001008 == 800 && itest.l *0x0100100c -le 800; then
    setenv opresult 5;
    # Pad to 17 complete 512-byte sectors: avoid legacy partial-sector writes.
    mw.b 0x01003040 0 1c0;
    if fatwrite mmc 0:1 0x01001000 ISVTRC.BIN 2200; then
     # A successful fatwrite command alone does not prove persistence.
     # Distinguish unreadable/missing file (3) from size/content mismatch (6).
     setenv opresult 3;
     setenv filesize 0;
     if fatload mmc 0:1 0x01004000 ISVTRC.BIN 2201; then
      setenv opresult 6;
      if itest.l ${filesize} == 2200 && cmp.b 0x01001000 0x01004000 2200; then setenv opresult 2; fi;
     fi;
    fi;
   fi;
  fi;
  setexpr opreply ${opresult} '*' 10;
  setexpr opreply ${opreply} '|' 2d000d;
  mw.l 0xFF706010 ${opreply} 1;
  setexpr.l opword *0xFF706014;
  while itest.l ${opword} != a44b0000; do setexpr.l opword *0xFF706014; done;
  mw.l 0xFF706010 2d0005 1;
 fi;
 if itest.l ${a4req} == ${a4stable} && itest.l ${a4sig} == a44b && itest.l ${a4cmd} != 0; then
  setexpr a4value ${a4req} '&' ff;
  setexpr a4extra ${a4req} '&' fc00;
  setexpr a4extra ${a4extra} / 4;
  setexpr a4value ${a4value} '|' ${a4extra};
  setenv a4result 4;
  if itest.l ${a4cmd} == 100; then
   setenv a4result 3;
   if fatload mmc 0:1 0x01000000 A4KSET.BIN 11; then
    setenv a4result 4;
    setenv a4versionok 0;
    if itest.l *0x01000004 == 1 && itest.l *0x01000008 -le 7f; then setenv a4versionok 1; fi;
    if itest.l *0x01000004 == 2 && itest.l *0x01000008 -le ff; then setenv a4versionok 1; fi;
    if itest.l *0x01000004 == 3 && itest.l *0x01000008 -le 1ff; then setenv a4versionok 1; fi;
    if itest.l *0x01000004 == 4 && itest.l *0x01000008 -le 3fff; then setenv a4versionok 1; fi;
    if itest.l ${filesize} == 10 && itest.l *0x01000000 == 41344b53 && itest.l ${a4versionok} == 1; then
     setexpr.l a4value *0x01000008;
     setexpr a4check ${a4value} '^' ffffffff;
     if itest.l *0x0100000c == ${a4check}; then
      setenv a4result 2;
      if itest.l *0x01000004 != 4; then setexpr a4value ${a4value} '|' 1400; fi;
     fi;
    fi;
   fi;
  fi;
  if itest.l ${a4cmd} == 200; then
   setexpr a4check ${a4value} '^' ffffffff;
   mw.l 0x01000000 41344b53 1;
   mw.l 0x01000004 4 1;
   mw.l 0x01000008 ${a4value} 1;
   mw.l 0x0100000c ${a4check} 1;
   setenv a4result 5;
   if fatwrite mmc 0:1 0x01000000 A4KSET.BIN 10; then
    setenv a4result 6;
    if fatload mmc 0:1 0x01000200 A4KSET.BIN 11; then
     if itest.l ${filesize} == 10 && itest.l *0x01000200 == 41344b53 && itest.l *0x01000204 == 4 && itest.l *0x01000208 == ${a4value} && itest.l *0x0100020c == ${a4check}; then setenv a4result 2; fi;
    fi;
   fi;
  fi;
  setexpr a4reply ${a4value} '&' ff;
  setexpr a4reply ${a4reply} '*' 100;
  setexpr a4extra ${a4value} '&' 100;
  setexpr a4extra ${a4extra} '*' 200;
  setexpr a4reply ${a4reply} '|' ${a4extra};
  setexpr a4effects ${a4value} '&' 3e00;
  setexpr a4effects ${a4effects} '*' 2000;
  setexpr a4reply ${a4reply} '|' ${a4effects};
  setexpr a4result ${a4result} '*' 10;
  setexpr a4reply ${a4reply} '|' ${a4result};
  setexpr a4reply ${a4reply} '|' 2d000d;
  mw.l 0xFF706010 ${a4reply} 1;
  # Hold ACK and payload until the FPGA releases its request.
  while itest.l ${a4cmd} != 0; do
   setexpr.l a4req *0xFF706014;
   setexpr a4cmd ${a4req} '&' 300;
  done;
  mw.l 0xFF706010 2d0005 1;
 fi;
 sleep 1;
done;
    fi;
   fi;
  fi;
 fi;
fi;
# Failure remains disarmed and cannot fall through to generic Linux bootcmd.
mw.l 0xFF706010 0 1;
echo A4K boot failed - video memory remains disabled;
while true; do sleep 1; done;
