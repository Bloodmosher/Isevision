// Copyright (c) 2027 Isevision project
// SPDX-License-Identifier: MIT
// Author and contributors: Bloodmosher
`timescale 1ns/1ps
module tb_ecs_control_window;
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
function [1:0] pattern(input integer age);
 begin
 if(age<0) pattern=0;
 else if(age==53) pattern=3;
 else if(age>=55 && age<=58) pattern=2;
 else if(age%64<32) pattern=1;
 else pattern=0;
 end
endfunction
reg [255:0] saved;
integer a,i;
initial begin
 repeat(3) @(negedge clk); reset_n=1;
 hs=0;tick;hs=1;repeat(320) tick;
 rgb=24'h000011;tick; // acquisition sample precedes age zero
 for(a=0;a<170;a=a+1) begin
 case(pattern(a))
 0:rgb=0;1:rgb=24'h000011;2:rgb=24'h006677;default:rgb=24'hffffff;
 endcase
 tick;
 end
 if(failure[63]!==1 || failure[42:32]!==11'd53 || failure[23:0]!==24'hffffff)
  $fatal(1,"first mismatch differs %h",failure);
 if(ws!==8'hc0) $fatal(1,"trace did not complete %h",ws);
 for(i=0;i<128;i=i+1)
  if(trace_data[255-i*2 -:2]!==pattern(i-10))
   $fatal(1,"trace index %0d actual %h expected %h",i,trace_data[255-i*2 -:2],pattern(i-10));
 saved=trace_data;
 hs=0;tick;hs=1;rgb=24'hffffff;repeat(400) tick;
 if(trace_data!==saved) $fatal(1,"frozen trace overwritten");
 clear=1;tick;clear=0;
 if(ws!==0 || trace_data!==0 || failure!==0) $fatal(1,"clear failed");
 $display("ECS CONTROL WINDOW PASS: sparse strobes, shifted marker, exact pre/post window, freeze and clear");
 $finish;
end
initial begin #1000000;$fatal(1,"timeout");end
endmodule
