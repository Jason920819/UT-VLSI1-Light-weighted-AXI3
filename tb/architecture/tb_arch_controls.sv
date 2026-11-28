`timescale 1ns/1ps
module tb_arch_controls;
  import axi3_pkg::*;
  logic clk=0;
  always #5 clk=~clk;
  logic rst_n;
  logic [1:0] request,grant;
  logic release_slot,owner,valid_owner;
  logic [1:0] aw,ar,aa,ra,wd,rd,allow_w,allow_r,busy;
  axi_arbiter #(.FAST_HANDOFF(ARCH_FAST_HANDOFF)) arb
    (clk,rst_n,request,release_slot,grant,owner,valid_owner);
  axi_master_tracker #(.FAST_HANDOFF(ARCH_FAST_HANDOFF),.SPLIT_RW(ARCH_SPLIT_RW)) tracker
    (clk,rst_n,aw,ar,aa,ra,wd,rd,allow_w,allow_r,busy);
  task automatic tick; @(posedge clk); @(negedge clk); endtask
  initial begin
    rst_n=0; request=0; release_slot=0; aw=0; ar=0; aa=0; ra=0; wd=0; rd=0;
    tick(); rst_n=1; request=3; tick();
    if(grant!=1) $fatal(1,"Initial arbiter preference");
    repeat(8) begin
      request=3; release_slot=0;
      begin
        bit locked_owner;
        locked_owner=owner;
        repeat(3) begin
          tick();
          if(owner!=locked_owner || grant!=(2'b01<<locked_owner)) $fatal(1,"Nonsticky grant");
        end
        $display("FINAL_CONTROL,sticky_owner");
      end
      release_slot=1;
      begin
        bit previous_owner;
        previous_owner=owner; tick();
        if(ARCH_FAST_HANDOFF) begin
          if(!valid_owner || owner==previous_owner) $fatal(1,"Direct handoff failed");
          $display("FINAL_CONTROL,direct_other_handoff");
        end else begin
          if(valid_owner) $fatal(1,"Unexpected direct handoff");
          release_slot=0; tick();
          if(!valid_owner || owner==previous_owner) $fatal(1,"Round-robin fairness failed");
          $display("FINAL_CONTROL,release_idle_gap");
        end
      end
      release_slot=0;
    end
    // The old owner's still-asserted request must never be reissued at release.
    request=2'b01<<owner; release_slot=1; tick();
    if(valid_owner) $fatal(1,"Regranted stale completing owner");
    $display("FINAL_CONTROL,stale_owner_rejected");
    release_slot=0; request=0;
    aw=3; ar=3; tick();
    if(ARCH_SPLIT_RW) begin
      if(allow_w!=3 || allow_r!=3) $fatal(1,"Independent reservation failed");
      aa=3; ra=3; tick(); aa=0; ra=0;
      if(allow_w!=3 || allow_r!=3) $fatal(1,"Independent active lanes failed");
      wd=3; tick(); wd=0;
      if(allow_r!=3) $fatal(1,"Write completion cancelled read");
      $display("FINAL_CONTROL,split_independent_lanes");
    end else begin
      if(allow_w!=3 || allow_r!=0) $fatal(1,"Shared initial preference failed");
      aa=3; tick(); aa=0; wd=3; tick(); wd=0;
      if(ARCH_FAST_HANDOFF) begin
        if(allow_r!=3 || allow_w!=0) $fatal(1,"Immediate direction rotation failed");
        $display("FINAL_CONTROL,completion_direction_rotation");
      end else begin
        if(busy!=0) $fatal(1,"Reference completion refill");
        tick(); if(allow_r!=3) $fatal(1,"Direction rotation failed");
        $display("FINAL_CONTROL,idle_direction_rotation");
      end
    end
    rst_n=0; tick();
    if(busy!=0 || grant!=0 || allow_r!=0 || allow_w!=0) $fatal(1,"Architecture reset failed");
    $display("FINAL_CONTROL,reset_no_owner");
    $display("PASS architecture controls profile=%0d",ARCH_PROFILE); $finish;
  end
  initial begin #10000; $fatal(1,"Control watchdog timeout"); end
endmodule
