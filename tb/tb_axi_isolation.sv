// Probe every external input between edges. A fully registered baseline must
// leave all external outputs unchanged until the next clock edge (reset aside).
`timescale 1ns/1ps
`default_nettype none
module tb_axi_isolation;
  import axi3_pkg::*;
  logic clk, rst_n;
  m_req_t [1:0] drive_m;
  s_rsp_t [1:0] drive_s;
  m_req_t mq [0:1];
  s_rsp_t sp [0:1];
  m_rsp_t mp [0:1];
  s_req_t sq [0:1];
  for (genvar p=0;p<2;p++) begin : g_wire
    assign mq[p]=drive_m[p];
    assign sp[p]=drive_s[p];
  end
  axi_interconnect_top dut(clk,rst_n,mq,mp,sq,sp);
  int probes;
  task automatic probe;
    m_req_t [1:0] saved_m;
    s_rsp_t [1:0] saved_s;
    m_rsp_t [1:0] saved_mp;
    s_req_t [1:0] saved_sq;
    logic [$bits(drive_m)-1:0] random_m;
    logic [$bits(drive_s)-1:0] random_s;
    // Let outputs settle from any rst_n change made by the caller in this time
    // step before taking the reference sample; reset is an allowed dependency.
    #1;
    saved_m=drive_m; saved_s=drive_s;
    for (int p=0;p<2;p++) begin saved_mp[p]=mp[p]; saved_sq[p]=sq[p]; end
    // Inputs may be nonsensical during the probe, but are restored before
    // sampling any edge, so no invalid transaction is ever clocked into RTL.
    for (int n=0;n<4;n++) begin
      for (int b=0;b<$bits(drive_m);b++) random_m[b]=1'($urandom);
      for (int b=0;b<$bits(drive_s);b++) random_s[b]=1'($urandom);
      drive_m=random_m; drive_s=random_s;
      #1;
      for (int p=0;p<2;p++)
        if (mp[p] !== saved_mp[p] || sq[p] !== saved_sq[p])
          $fatal(1,"External combinational path found on port %0d",p);
      probes++;
    end
    drive_m=saved_m; drive_s=saved_s; #1;
  endtask
  task automatic tick;
    if (rst_n) probe();
    clk=1; #1; clk=0; #1;
  endtask
  initial begin
    clk=0; rst_n=0; drive_m='0; drive_s='0; probes=0;
    tick(); rst_n=1;
    // Exercise address reservation, downstream address stall and W buffering.
    drive_m[0].aw={2'd2,32'h40,4'd1,SIZE_FULL,BURST_INCR};
    drive_m[0].awvalid=1;
    while (!mp[0].awready) tick();
    tick(); drive_m[0].awvalid=0;
    repeat (4) tick();
    drive_s[0].awready=1;
    while (!sq[0].awvalid) tick();
    tick(); drive_s[0].awready=0;
    for (int beat=0;beat<2;beat++) begin
      drive_m[0].w={2'd2,{96'd0,32'(beat+1)},16'hffff,(beat == 1)};
      drive_m[0].wvalid=1;
      while (!mp[0].wready) tick();
      tick(); drive_m[0].wvalid=0;
      repeat (3) tick();
      drive_s[0].wready=1;
      while (!sq[0].wvalid) tick();
      tick(); drive_s[0].wready=0;
    end
    drive_s[0].b={3'b010,RESP_OKAY}; drive_s[0].bvalid=1;
    while (!sq[0].bready) tick();
    tick(); drive_s[0].bvalid=0;
    repeat (4) tick(); drive_m[0].bready=1;
    while (!mp[0].bvalid) tick();
    tick(); drive_m[0].bready=0;
    // Exercise AR and both intermediate/final R buffers under backpressure.
    drive_m[1].ar={2'd1,32'h10040,4'd1,SIZE_FULL,BURST_INCR};
    drive_m[1].arvalid=1;
    while (!mp[1].arready) tick();
    tick(); drive_m[1].arvalid=0;
    repeat (3) tick(); drive_s[1].arready=1;
    while (!sq[1].arvalid) tick();
    tick(); drive_s[1].arready=0;
    for (int beat=0;beat<2;beat++) begin
      drive_s[1].r={3'b101,{96'd0,32'(beat+100)},RESP_OKAY,(beat == 1)};
      drive_s[1].rvalid=1;
      while (!sq[1].rready) tick();
      tick(); drive_s[1].rvalid=0;
      repeat (4) tick(); drive_m[1].rready=1;
      while (!mp[1].rvalid) tick();
      tick(); drive_m[1].rready=0;
    end
    repeat (3) tick();
    $display("PASS isolation: %0d between-edge perturbations across address/data/response states",probes);
    $finish;
  end
  // A separate timeout also catches a broken test driver or missing handshake.
  initial begin #100000; $fatal(1,"Isolation watchdog timeout"); end
endmodule
`default_nettype wire
