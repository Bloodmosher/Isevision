// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
`timescale 1ns/1ps
module tb_ecs_control_alignment;
reg clk=0; always #5 clk=~clk;
reg reset_n=0,clear=0,sample_ce=0,hs=1,vs=1;
reg [23:0] rgb=0;
wire [255:0] trace_data,status;
wire [63:0] failure;
wire [7:0] ws;
wire accepted; wire [19:0] word_value;
ecs_isevision_fb_live_control #(.ENABLE_GAME_CONTROL(1)) dut(
 .clk,.reset_n,.clear,.sample_ce,.hs,.vs,.rgb,
 .accepted_pulse(accepted),.accepted_word(word_value),.failure_sample(failure),
 .sample_window(trace_data),.window_status(ws),.status);
integer cycles=0;
task tick;
begin
 @(negedge clk); sample_ce=1;
 @(posedge clk); #1;
 @(negedge clk); sample_ce=0;
 repeat(2+(cycles%3)) @(negedge clk);
 cycles=cycles+1;
end endtask
integer pulses=0;
reg [19:0] observed;
always @(posedge clk) if(accepted) begin pulses=pulses+1; observed=word_value; end
// Every case uses actual acquisition and sparse source strobes. No forced state.
task send(input [19:0] value,input integer alignment,input integer corrupt,input integer expected);
integer n,slot,bit_index,shift,before_count;
begin
 before_count=pulses;
 hs=0;rgb=0;tick;hs=1;repeat(320) tick;
 rgb=24'h000011;tick;
 for(n=0;n<1280;n=n+1) begin
  slot=(n/4)%16;bit_index=n/64;
  shift=alignment==2 ? bit_index%2 : alignment;
  rgb=slot<8 ? 24'h000011:0;
  if(slot==(value[19-bit_index] ? shift:13+shift)) rgb=24'h006677;
  if(n==corrupt) rgb=24'hffffff;
  tick;
 end
 rgb=0;repeat(20) tick;
 if(pulses-before_count!=expected) $fatal(1,"alignment %0d corrupt %0d value %h pulses %0d",alignment,corrupt,value,pulses-before_count);
 if(expected && observed!==value) $fatal(1,"word mismatch %h != %h",observed,value);
end endtask
initial begin
 repeat(3) @(negedge clk);reset_n=1;
 send(20'h00275,0,-1,1);
 send(20'h00275,1,-1,1);
 send(20'ha5a55,0,-1,1);
 send(20'ha5a55,1,-1,1);
 send(20'hffff5,1,-1,1);
 send(20'h00005,1,-1,1);
 send(20'ha5a55,2,-1,0); // individually valid bits, inconsistent whole-word alignment
 send(20'ha5a55,1,53,0);
 send(20'ha5a55,0,701,0);
 send(20'ha5a54,1,-1,0); // invalid suffix
 send(20'h00275,1,-1,1); // subsequent valid line recovers
 $display("ECS CONTROL ALIGNMENT PASS: both complete encodings, sparse strobes, mixed alignment/corruption/suffix rejection and recovery");
 $finish;
end
initial begin #10000000;$fatal(1,"timeout");end
endmodule
