// Self-checking fabric regression. Drivers change signals on falling edges;
// monitors sample rising-edge handshakes just as real endpoints do.
`timescale 1ns/1ps
`default_nettype none
module tb_axi_interconnect;
  import axi3_pkg::*;
  logic clk;
  always #5 clk = ~clk;
  logic rst_n;
  m_req_t [1:0] driver_req;
  m_req_t mq [0:1];
  // A packed driver vector makes task writes visible across the unpacked port
  // boundary on older Verilator releases as well as current simulators.
  assign mq[0] = driver_req[0];
  assign mq[1] = driver_req[1];
  m_rsp_t mp [0:1];
  s_req_t sq [0:1];
  s_rsp_t sp [0:1];
  axi_interconnect_top dut(clk, rst_n, mq, mp, sq, sp);

  // Model and scoreboard memories are deliberately separate. Every byte lane
  // is checked, including bytes left unchanged by sparse or zero WSTRB.
  logic [127:0] memory [0:1][0:4095];
  logic [127:0] expected [0:1][0:4095];
  s_a_t wa [0:1], ra [0:1];
  logic wb [0:1], rb [0:1];
  int wi [0:1], ri [0:1];
  int addresses, writes, reads;
  int active [0:1];
  int cycle;
  int seed;
  int unused_seed;
  string stage;
  string driver_stage [0:1];
  logic force_aw_stall, force_ar_stall;
  logic bad_bid, bad_rid, bad_rlast;
  int stall_aw, stall_w, stall_b, stall_ar, stall_r;

  // Each slave accepts a read and write independently. Random READY and gaps
  // exercise all five channels; registered B/R remain stable while stalled.
  for (genvar s=0; s<2; s++) begin : g_model
    always @(posedge clk) begin
      if (!rst_n) begin
        sp[s] <= '0;
        wb[s] <= 0;
        rb[s] <= 0;
        wa[s] <= '0;
        ra[s] <= '0;
        wi[s] <= 0;
        ri[s] <= 0;
      end else begin
        sp[s].awready <= !wb[s] && !sp[s].bvalid && !force_aw_stall && ($urandom_range(0,3) != 0);
        sp[s].arready <= !rb[s] && !force_ar_stall && ($urandom_range(0,3) != 0);
        sp[s].wready <= wb[s] && ($urandom_range(0,3) != 0);
        if (sq[s].awvalid && sp[s].awready) begin
          if (wb[s]) $fatal(1,"Duplicate AW at slave %0d",s);
          wa[s] <= sq[s].aw;
          wb[s] <= 1;
          wi[s] <= 0;
          sp[s].awready <= 0;
        end
        if (sq[s].wvalid && sp[s].wready) begin
          if (!wb[s] || sq[s].w.id != wa[s].id ||
              sq[s].w.last != (wi[s] == int'(wa[s].len)))
            $fatal(1,"Invalid W routing/count/ID");
          for (int b=0;b<16;b++)
            if (sq[s].w.strb[b]) memory[s][int'(wa[s].addr[15:4])+wi[s]][8*b+:8] <= sq[s].w.data[8*b+:8];
          wi[s] <= wi[s]+1;
          if (sq[s].w.last) begin
            wb[s] <= 0;
            sp[s].wready <= 0;
            sp[s].bvalid <= 1;
            // Exercise non-OKAY responses as well as normal completion.
            sp[s].b <= {wa[s].id ^ (bad_bid ? 3'b100 : 3'b000),
                        (wa[s].id[0] ? RESP_SLVERR : RESP_OKAY)};
          end
        end
        if (sp[s].bvalid && sq[s].bready) sp[s].bvalid <= 0;
        if (sq[s].arvalid && sp[s].arready) begin
          if (rb[s]) $fatal(1,"Duplicate AR at slave %0d",s);
          ra[s] <= sq[s].ar;
          rb[s] <= 1;
          ri[s] <= 0;
          sp[s].arready <= 0;
        end
        if (sp[s].rvalid && sq[s].rready) begin
          sp[s].rvalid <= 0;
          ri[s] <= ri[s]+1;
          if (sp[s].r.last) rb[s] <= 0;
        end
        if (rb[s] && !sp[s].rvalid && ($urandom_range(0,3) != 0)) begin
          sp[s].rvalid <= 1;
          sp[s].r <= {ra[s].id ^ (bad_rid ? 3'b100 : 3'b000),
            memory[s][int'(ra[s].addr[15:4])+ri[s]],
            (ra[s].id[0] ? RESP_DECERR : RESP_OKAY),
            ((ri[s] == int'(ra[s].len)) ^ bad_rlast)};
        end
      end
    end
  end

  // Transaction accounting is independent of the DUT's tracker state.
  // Simultaneous AR/AW acceptance or an address while busy is an error.
  always @(posedge clk) begin
    cycle <= cycle+1;
    if (cycle > 30000) begin
      $display("TIMEOUT stage=%s driver0=%s driver1=%s",stage,driver_stage[0],driver_stage[1]);
      $display("tracker=%p read phase=%p owned=%b owner=%b write phase=%p owned=%b owner=%b",
        dut.u_tracker.state_q,dut.u_read.phase_q,dut.u_read.owned,dut.u_read.owner,
        dut.u_write.phase_q,dut.u_write.owned,dut.u_write.owner);
      for (int p=0;p<2;p++)
        $display("port%0d driver_req=%h mp=%h sq=%h sp=%h",p,driver_req[p],mp[p],sq[p],sp[p]);
      $fatal(1,"Watchdog timeout");
    end
    for (int m=0;m<2;m++) begin
      if (!rst_n) active[m] = 0;
      else begin
        if ((driver_req[m].awvalid && mp[m].awready) || (driver_req[m].arvalid && mp[m].arready)) begin
          if (active[m] != 0 || ((driver_req[m].awvalid && mp[m].awready) && (driver_req[m].arvalid && mp[m].arready)))
            $fatal(1,"Master %0d exceeded one total outstanding",m);
          active[m] = 1;
          addresses++;
        end
        if (mp[m].bvalid && driver_req[m].bready) begin
          if (active[m] != 1) $fatal(1,"Unexpected B");
          active[m] = 0;
          writes++;
        end
        if (mp[m].rvalid && driver_req[m].rready && mp[m].r.last) begin
          if (active[m] != 1) $fatal(1,"Unexpected final R");
          active[m] = 0;
          reads++;
        end
      end
    end
    if (rst_n) for (int s=0;s<2;s++) begin
      if (sq[s].awvalid && !sp[s].awready) stall_aw++;
      if (sq[s].wvalid && !sp[s].wready) stall_w++;
      if (mp[s].bvalid && !driver_req[s].bready) stall_b++;
      if (sq[s].arvalid && !sp[s].arready) stall_ar++;
      if (mp[s].rvalid && !driver_req[s].rready) stall_r++;
      if (sq[s].awvalid && sp[s].awready)
        if (!(driver_req[sq[s].aw.id[2]].awvalid && mp[sq[s].aw.id[2]].awready) ||
            sq[s].aw != {sq[s].aw.id[2],driver_req[sq[s].aw.id[2]].aw}) $fatal(1,"AW payload mismatch");
      if (sq[s].arvalid && sp[s].arready)
        if (!(driver_req[sq[s].ar.id[2]].arvalid && mp[sq[s].ar.id[2]].arready) ||
            sq[s].ar != {sq[s].ar.id[2],driver_req[sq[s].ar.id[2]].ar}) $fatal(1,"AR payload mismatch");
    end
  end

  // Temporal assertions check the entire payload, rather than only VALID.
  for (genvar s=0;s<2;s++) begin : g_stability
    assert property (@(posedge clk) disable iff (!rst_n)
      sq[s].awvalid && !sp[s].awready |=> sq[s].awvalid && $stable(sq[s].aw));
    assert property (@(posedge clk) disable iff (!rst_n)
      sq[s].arvalid && !sp[s].arready |=> sq[s].arvalid && $stable(sq[s].ar));
    assert property (@(posedge clk) disable iff (!rst_n)
      sq[s].wvalid && !sp[s].wready |=> sq[s].wvalid && $stable(sq[s].w));
    assert property (@(posedge clk) disable iff (!rst_n)
      mp[s].bvalid && !driver_req[s].bready |=> mp[s].bvalid && $stable(mp[s].b));
    assert property (@(posedge clk) disable iff (!rst_n)
      mp[s].rvalid && !driver_req[s].rready |=> mp[s].rvalid && $stable(mp[s].r));
  end

  task automatic reset_fabric;
    @(negedge clk);
    rst_n = 0;
    driver_req[0] = '0;
    driver_req[1] = '0;
    repeat (3) @(negedge clk);
    if (mp[0] != '0 || mp[1] != '0 || sq[0] != '0 || sq[1] != '0) $fatal(1,"Reset outputs");
    rst_n = 1;
  endtask

  // Small channel drivers are also used to reset an intentionally unfinished
  // transaction. Such resets abandon traffic at both ends, as the spec requires.
  task automatic send_aw(input int beats);
    @(negedge clk);
    driver_req[0].aw = address(0,32,beats,0); driver_req[0].awvalid = 1;
    do @(posedge clk); while (!mp[0].awready);
    @(negedge clk); driver_req[0].awvalid = 0;
  endtask
  task automatic send_w(input logic last);
    driver_req[0].w = {2'd0,128'd0,16'd0,last}; driver_req[0].wvalid = 1;
    do @(posedge clk); while (!mp[0].wready);
    @(negedge clk); driver_req[0].wvalid = 0;
  endtask
  task automatic send_ar(input int beats);
    @(negedge clk);
    driver_req[0].ar = address(0,32,beats,0); driver_req[0].arvalid = 1;
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid = 0;
  endtask

  function automatic m_a_t address(input int s, index, beats, id);
    return {2'(id), 32'((s<<16)+(index<<4)), 4'(beats-1), SIZE_FULL, BURST_INCR};
  endfunction

  task automatic write_tx(input int m,s,index,beats,id,early);
    logic [127:0] data;
    logic [15:0] mask;
    driver_stage[m] = $sformatf("write m%0d s%0d index%0d: AW",m,s,index);
    @(negedge clk);
    driver_req[m].aw = address(s,index,beats,id);
    driver_req[m].awvalid = 1;
    // Presenting W before AW is legal. The first beat must remain unchanged.
    data = {$urandom,$urandom,$urandom,$urandom};
    mask = 16'($urandom);
    driver_req[m].w = {2'(id), data, mask, (beats == 1)};
    driver_req[m].wvalid = (early != 0);
    do @(posedge clk); while (!mp[m].awready);
    if (mp[m].wready) $fatal(1,"W accepted before registered AW");
    @(negedge clk);
    driver_req[m].awvalid = 0;
    driver_stage[m] = "write: W";
    for (int beat=0;beat<beats;beat++) begin
      if (beat != 0 || early == 0) begin
        repeat ($urandom_range(0,4)) @(negedge clk);
        data = {$urandom,$urandom,$urandom,$urandom};
        // Include deterministic zero/sparse/full byte-mask cases.
        case (index % 3)
          0: mask = 16'h0000;
          1: mask = 16'h8001;
          default: mask = 16'hffff;
        endcase
        driver_req[m].w = {2'(id),data,mask,(beat == beats-1)};
      end
      driver_req[m].wvalid = 1;
      do @(posedge clk); while (!mp[m].wready);
      for (int b=0;b<16;b++) if (mask[b]) expected[s][index+beat][8*b+:8] = data[8*b+:8];
      @(negedge clk);
      driver_req[m].wvalid = 0;
    end
    repeat (5) @(negedge clk);
    driver_req[m].bready = 1;
    driver_stage[m] = "write: B";
    do @(posedge clk); while (!mp[m].bvalid);
    if (mp[m].b.id != 2'(id) || mp[m].b.resp != ((id & 1) != 0 ? RESP_SLVERR : RESP_OKAY))
      $fatal(1,"B ID/response mismatch");
    @(negedge clk);
    driver_req[m].bready = 0;
  endtask

  task automatic read_tx(input int m,s,index,beats,id);
    driver_stage[m] = $sformatf("read m%0d s%0d index%0d: AR",m,s,index);
    @(negedge clk);
    driver_req[m].ar = address(s,index,beats,id);
    driver_req[m].arvalid = 1;
    do @(posedge clk); while (!mp[m].arready);
    @(negedge clk);
    driver_req[m].arvalid = 0;
    driver_stage[m] = "read: R";
    for (int beat=0;beat<beats;beat++) begin
      repeat (5) @(negedge clk);
      driver_req[m].rready = 1;
      do @(posedge clk); while (!mp[m].rvalid);
      if (mp[m].r.id != 2'(id) || mp[m].r.data !== expected[s][index+beat] ||
          mp[m].r.last != (beat == beats-1) ||
          mp[m].r.resp != ((id & 1) != 0 ? RESP_DECERR : RESP_OKAY))
        $fatal(1,"R data/ID/count/response mismatch m=%0d s=%0d index=%0d beat=%0d",m,s,index,beat);
      @(negedge clk);
      driver_req[m].rready = 0;
    end
  endtask

  task automatic traffic(input int m);
    int s,index,beats,id;
    for (int n=0;n<70;n++) begin
      s = int'($urandom_range(0,1));
      index = m*512 + 2*int'($urandom_range(0,63));
      beats = int'($urandom_range(1,2));
      id = int'($urandom_range(0,3));
      write_tx(m,s,index,beats,id,n%2);
      read_tx(m,s,index,beats,id);
    end
  endtask

  initial begin
    clk=0; rst_n=0; seed=1; cycle=0;
    addresses=0; writes=0; reads=0;
    force_aw_stall=0; force_ar_stall=0;
    bad_bid=0; bad_rid=0; bad_rlast=0;
    stall_aw=0; stall_w=0; stall_b=0; stall_ar=0; stall_r=0;
    driver_req[0]='0; driver_req[1]='0;
    stage="AW-first"; driver_stage[0]="idle"; driver_stage[1]="idle";
    if ($value$plusargs("SEED=%d",seed)) begin end
    unused_seed = $urandom(seed);
    for (int s=0;s<2;s++) for (int a=0;a<4096;a++) begin
      memory[s][a] = '0;
      expected[s][a] = '0;
    end
    reset_fabric();
    // AW-first admission: AR stays pending until the write response completes.
    fork
      begin
        @(negedge clk);
        driver_req[0].ar = address(1,8,1,2);
        driver_req[0].arvalid = 1;
      end
      write_tx(0,0,4,2,3,1);
    join
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid = 0; driver_req[0].rready = 1;
    do @(posedge clk); while (!mp[0].rvalid);
    @(negedge clk); driver_req[0].rready = 0;

    // A reserved, stalled AR must survive a later AW from the same master.
    stage="late AW";
    force_ar_stall = 1;
    repeat (3) @(negedge clk);
    driver_req[0].ar = address(0,16,1,1); driver_req[0].arvalid = 1;
    repeat (5) @(negedge clk);
    driver_req[0].aw = address(1,20,1,0); driver_req[0].awvalid = 1;
    repeat (5) begin
      @(negedge clk);
      if (!sq[0].arvalid || mp[0].awready || sq[1].awvalid) $fatal(1,"Late AW preempted read");
    end
    force_ar_stall = 0;
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid = 0; driver_req[0].rready = 1;
    do @(posedge clk); while (!mp[0].rvalid);
    @(negedge clk); driver_req[0].rready = 0;
    // Complete the AW that was held pending throughout the read.
    do @(posedge clk); while (!mp[0].awready);
    @(negedge clk); driver_req[0].awvalid = 0;
    driver_req[0].w = {2'd0,128'd0,16'd0,1'b1}; driver_req[0].wvalid = 1;
    do @(posedge clk); while (!mp[0].wready);
    @(negedge clk); driver_req[0].wvalid = 0; driver_req[0].bready = 1;
    do @(posedge clk); while (!mp[0].bvalid);
    @(negedge clk); driver_req[0].bready = 0;

    // A next address can remain VALID while the current transaction is busy.
    stage="next address";
    // It must not reserve the other slave merely because allow is still high.
    send_aw(1);
    driver_req[0].aw = address(1,40,1,1); driver_req[0].awvalid = 1;
    send_w(1);
    repeat (8) begin
      @(negedge clk);
      if (sq[1].awvalid || mp[0].awready) $fatal(1,"Next AW bypassed active transaction");
    end
    driver_req[0].bready = 1;
    do @(posedge clk); while (!mp[0].bvalid);
    @(negedge clk); driver_req[0].bready = 0;
    do @(posedge clk); while (!mp[0].awready);
    @(negedge clk); driver_req[0].awvalid = 0;
    driver_req[0].w = {2'd1,128'd0,16'd0,1'b1}; driver_req[0].wvalid = 1;
    do @(posedge clk); while (!mp[0].wready);
    @(negedge clk); driver_req[0].wvalid = 0; driver_req[0].bready = 1;
    do @(posedge clk); while (!mp[0].bvalid);
    @(negedge clk); driver_req[0].bready = 0;
    send_ar(1);
    driver_req[0].ar = address(1,40,1,2); driver_req[0].arvalid = 1;
    repeat (8) begin
      @(negedge clk);
      if (sq[1].arvalid || mp[0].arready) $fatal(1,"Next AR bypassed active transaction");
    end
    driver_req[0].rready = 1;
    do @(posedge clk); while (!mp[0].rvalid);
    @(negedge clk); driver_req[0].rready = 0;
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid = 0; driver_req[0].rready = 1;
    do @(posedge clk); while (!mp[0].rvalid);
    @(negedge clk); driver_req[0].rready = 0;

    // Concurrent reads/writes hit both slaves and compete for the same slots.
    stage="concurrent/random traffic";
    fork write_tx(0,0,32,2,0,1); read_tx(1,0,600,2,0); join
    fork read_tx(0,1,32,2,2); read_tx(1,1,600,2,2); join
    fork traffic(0); traffic(1); join
    // Deterministically visit every master/slave/length/local-ID combination.
    stage="matrix";
    for (int m=0;m<2;m++) for (int s=0;s<2;s++)
      for (int beats=1;beats<=2;beats++) for (int id=0;id<4;id++) begin
        write_tx(m,s,800+id*2,beats,id,id%2);
        read_tx(m,s,800+id*2,beats,id);
      end
    // Legal boundary cases: two beats at FE0 and one beat at FF0.
    stage="boundary";
    write_tx(0,0,254,2,0,0); read_tx(0,0,254,2,0);
    write_tx(1,1,255,1,3,1); read_tx(1,1,255,1,3);
    repeat (3) @(negedge clk);
    if (active[0] != 0 || active[1] != 0 || addresses != writes+reads) $fatal(1,"Lost transaction");
    if (stall_aw == 0 || stall_w == 0 || stall_b == 0 || stall_ar == 0 || stall_r == 0)
      $fatal(1,"Missing channel stall coverage");
    $display("TRAFFIC PASS addresses=%0d writes=%0d reads=%0d",addresses,writes,reads);
    $display("STALL COVERAGE AW=%0d W=%0d B=%0d AR=%0d R=%0d",stall_aw,stall_w,stall_b,stall_ar,stall_r);

    // Every unsupported address case must stall without a downstream offer.
    stage="invalid address";
    for (int bad=0;bad<7;bad++) begin
      reset_fabric();
      driver_req[0].aw = address(0,4,1,0);
      case (bad)
        0: driver_req[0].aw.addr = 32'h00020000;
        1: driver_req[0].aw.addr = 32'h00000001;
        2: driver_req[0].aw.size = 3'd3;
        3: driver_req[0].aw.burst = 2'd0;
        4: driver_req[0].aw.len = 4'd2;
        5: begin driver_req[0].aw.addr = 32'h00000ff0; driver_req[0].aw.len = 1; end
        6: begin driver_req[0].aw.addr = 32'h0000fff0; driver_req[0].aw.len = 1; end
      endcase
      driver_req[1].ar = driver_req[0].aw;
      driver_req[0].awvalid = 1; driver_req[1].arvalid = 1;
      repeat (12) begin
        @(negedge clk);
        if (mp[0].awready || mp[1].arready || sq[0].awvalid || sq[1].awvalid || sq[0].arvalid || sq[1].arvalid)
          $fatal(1,"Illegal address accepted, case %0d",bad);
      end
    end
    // Reset must flush a reserved downstream offer while READY is low.
    stage="reset and negative data";
    reset_fabric();
    force_aw_stall = 1;
    repeat (3) @(negedge clk);
    driver_req[0].aw = address(0,4,1,0); driver_req[0].awvalid = 1;
    repeat (6) @(negedge clk);
    if (!sq[0].awvalid) $fatal(1,"Missing stalled offer");
    reset_fabric();
    force_aw_stall = 0;
    // Reset during a two-beat write, before its second beat.
    send_aw(2); send_w(0); reset_fabric();
    // Reset a completed write whose B is held under backpressure.
    send_aw(1); send_w(1);
    repeat (5) @(negedge clk);
    if (!mp[0].bvalid) $fatal(1,"Missing stalled B");
    reset_fabric();
    // Reset both an intermediate R and a final R held under backpressure.
    send_ar(2);
    do @(negedge clk); while (!mp[0].rvalid);
    reset_fabric();
    send_ar(1);
    do @(negedge clk); while (!mp[0].rvalid);
    reset_fabric();
    // Malformed traffic is intentionally isolated: check containment, then
    // reset instead of promising recovery from an endpoint contract violation.
    send_aw(1);
    driver_req[0].w = {2'd1,128'd0,16'd0,1'b1}; driver_req[0].wvalid = 1;
    repeat (5) begin
      @(negedge clk);
      if (mp[0].wready || sq[0].wvalid) $fatal(1,"Wrong WID escaped");
    end
    reset_fabric();
    send_aw(1);
    driver_req[0].w = {2'd0,128'd0,16'd0,1'b0}; driver_req[0].wvalid = 1;
    repeat (5) begin
      @(negedge clk);
      if (mp[0].wready || sq[0].wvalid) $fatal(1,"Wrong WLAST escaped");
    end
    reset_fabric();
    bad_bid = 1; send_aw(1); send_w(1);
    repeat (5) begin
      @(negedge clk);
      if (mp[0].bvalid || mp[1].bvalid || sq[0].bready) $fatal(1,"Wrong BID escaped");
    end
    reset_fabric(); bad_bid = 0;
    for (int bad=0;bad<2;bad++) begin
      bad_rid = (bad == 0); bad_rlast = (bad == 1);
      send_ar(1);
      repeat (12) begin
        @(negedge clk);
        if (mp[0].rvalid || mp[1].rvalid || sq[0].rready) $fatal(1,"Wrong RID/RLAST escaped");
      end
      if (!sp[0].rvalid) $fatal(1,"Negative test did not inject R");
      reset_fabric();
    end
    bad_rid = 0; bad_rlast = 0;
    write_tx(0,0,10,1,0,0); read_tx(0,0,10,1,0);
    $display("PASS seed=%0d cycles=%0d: data, IDs, strobes, bursts, stalls, admission, legality, reset",seed,cycle);
    $finish;
  end
endmodule
`default_nettype wire
