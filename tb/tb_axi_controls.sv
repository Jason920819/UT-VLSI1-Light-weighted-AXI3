// Directed control tests supplement the end-to-end data scoreboard.
`timescale 1ns/1ps
`default_nettype none
module tb_axi_controls;
  logic clk;
  always #5 clk=~clk;
  logic rst_n;
  logic [1:0] request, grant;
  logic release_slot, owner, valid_owner;
  logic [1:0] aw, ar, aa, ra, wd, rd;
  logic [1:0] allow_w, allow_r, busy;
  axi_arbiter arb(clk,rst_n,request,release_slot,grant,owner,valid_owner);
  axi_master_tracker tracker(clk,rst_n,aw,ar,aa,ra,wd,rd,allow_w,allow_r,busy);

  // Sample state half a cycle after its update, avoiding testbench races.
  task automatic tick;
    @(posedge clk); @(negedge clk);
  endtask
  initial begin
    clk=0; rst_n=0; request=0; release_slot=0;
    aw=0; ar=0; aa=0; ra=0; wd=0; rd=0;
    tick(); rst_n=1;
    request=2'b11; tick();
    if (!valid_owner || owner != 0 || grant != 1) $fatal(1,"Reset preference");
    request=2'b10;
    repeat (4) begin
      tick();
      if (grant != 1) $fatal(1,"Grant changed without release");
    end
    release_slot=1; tick();
    if (valid_owner || grant != 0) $fatal(1,"Release must not regrant");
    release_slot=0; request=3; tick();
    if (owner != 1 || grant != 2) $fatal(1,"Round robin failed");
    // Both contenders remain eligible: each completion rotates preference.
    for (int n=0;n<8;n++) begin
      release_slot=1; tick();
      if (valid_owner) $fatal(1,"Completion-edge regrant");
      release_slot=0; tick();
      if (owner != 1'(n%2)) $fatal(1,"Persistent contention fairness");
    end
    release_slot=1; tick(); release_slot=0;
    request=0; repeat (3) tick();
    // Preference is M0 here; M1 must still win as the sole requester.
    request=2; tick();
    if (grant != 2) $fatal(1,"Sole-requester fallback");

    // Simultaneous directions reserve writes for both masters.
    aw=3; ar=3; tick();
    if (allow_w != 3 || allow_r != 0 || busy != 3) $fatal(1,"AW-first reservation");
    aw=0; repeat (3) tick();
    if (allow_w != 3 || allow_r != 0) $fatal(1,"Reservation was not sticky");
    aa=3; tick(); aa=0; wd=3; tick(); wd=0;
    if (allow_w != 0 || allow_r != 0 || busy != 0) $fatal(1,"Completion refill");
    tick();
    if (allow_r != 3 || allow_w != 0) $fatal(1,"Pending read admission");
    aw=3; ra=3; tick(); ra=0;
    if (allow_r != 3 || allow_w != 0) $fatal(1,"Late AW preemption");
    rd=3; tick(); rd=0;
    if (busy != 0) $fatal(1,"Read completion");
    // Reset abandons active owners/reservations and restores M0 preference.
    rst_n=0; tick();
    if (grant != 0 || busy != 0 || allow_w != 0 || allow_r != 0) $fatal(1,"Reset controls");
    rst_n=1; request=3; tick();
    if (grant != 1) $fatal(1,"Reset did not restore M0");
    $display("PASS controls: sticky grants, round robin, fallback, AW-first, no refill, reset");
    $finish;
  end
endmodule
`default_nettype wire
