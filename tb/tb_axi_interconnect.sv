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
  m_rsp_t wrapper_mp [0:1];
  s_req_t wrapper_sq [0:1];
  axi_if_record_harness wrapper_check(clk,rst_n,mq,wrapper_mp,wrapper_sq,sp);
  // The public interface wrapper must behave exactly like the record core.
  always @(negedge clk) if (rst_n) for (int p=0;p<2;p++)
    if (mp[p] !== wrapper_mp[p] || sq[p] !== wrapper_sq[p])
      $fatal(1,"Public interface wrapper wiring mismatch at port %0d",p);

  // Model and scoreboard memories are deliberately separate. Every byte lane
  // is checked, including bytes left unchanged by sparse or zero WSTRB.
  logic [127:0] memory [0:1][0:4095];
  logic [127:0] expected [0:1][0:4095];
  s_a_t wa [0:1], ra [0:1];
  logic wb [0:1], rb [0:1];
  int wi [0:1], ri [0:1];
  int addresses, writes, reads;
  int active [0:1];
  bit active_read [0:1];
  int read_left [0:1], write_left [0:1];
  int cycle;
  int seed;
  int unused_seed;
  int fault;
  bit benchmark;
  m_a_t accepted_aw [0:1], accepted_ar [0:1];
  int accepted_cycle [0:1];
  int read_latency_sum, write_latency_sum, beats_total;
  int read_forwarded_m [0:1], write_forwarded_m [0:1];
  string stage;
  string driver_stage [0:1];
  logic force_aw_stall, force_ar_stall;
  logic bad_bid, bad_rid, bad_rlast, bad_bresp, bad_rresp;
  bit override_mask;
  logic [15:0] forced_mask;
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
        sp[s].awready <= !wb[s] && !sp[s].bvalid && !force_aw_stall && (benchmark || ($urandom_range(0,3) != 0));
        sp[s].arready <= !rb[s] && !force_ar_stall && (benchmark || ($urandom_range(0,3) != 0));
        sp[s].wready <= wb[s] && (benchmark || ($urandom_range(0,3) != 0));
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
                        (bad_bresp ? 2'b01 : (wa[s].id[0] ? RESP_SLVERR : RESP_OKAY))};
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
          else if (benchmark) begin
            // The benchmark slave can supply a beat every cycle. Do not hide
            // candidate throughput improvements behind a slow response model.
            sp[s].rvalid <= 1;
            sp[s].r <= {ra[s].id, memory[s][int'(ra[s].addr[15:4])+ri[s]+1],
              (ra[s].id[0] ? RESP_DECERR : RESP_OKAY), (ri[s]+1 == int'(ra[s].len))};
          end
        end
        if (rb[s] && !sp[s].rvalid && (benchmark || ($urandom_range(0,3) != 0))) begin
          sp[s].rvalid <= 1;
          sp[s].r <= {ra[s].id ^ (bad_rid ? 3'b100 : 3'b000),
            memory[s][int'(ra[s].addr[15:4])+ri[s]],
            (bad_rresp ? 2'b01 : (ra[s].id[0] ? RESP_DECERR : RESP_OKAY)),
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
      // Keep diagnostics black-box so optimized implementations can change
      // their internal hierarchy without changing the frozen workload.
      for (int p=0;p<2;p++)
        $display("port%0d driver_req=%h mp=%h sq=%h sp=%h",p,driver_req[p],mp[p],sq[p],sp[p]);
      $fatal(1,"Watchdog timeout");
    end
    for (int m=0;m<2;m++) begin
      if (!rst_n) begin active[m]=0; active_read[m]=0; read_left[m]=0; write_left[m]=0; end
      else begin
        if ((driver_req[m].awvalid && mp[m].awready) || (driver_req[m].arvalid && mp[m].arready)) begin
          if (active[m] != 0 || ((driver_req[m].awvalid && mp[m].awready) && (driver_req[m].arvalid && mp[m].arready)))
            $fatal(1,"Master %0d exceeded one total outstanding",m);
          active[m] = 1;
          accepted_cycle[m] = cycle;
          if (driver_req[m].awvalid && mp[m].awready) begin
            accepted_aw[m]=driver_req[m].aw;
            active_read[m]=0; write_left[m]=int'(driver_req[m].aw.len)+1;
          end else begin
            accepted_ar[m]=driver_req[m].ar;
            active_read[m]=1; read_left[m]=int'(driver_req[m].ar.len)+1;
          end
          addresses++;
        end
        if (driver_req[m].wvalid && mp[m].wready) begin
          if (active[m] != 1 || active_read[m] || write_left[m] <= 0)
            $fatal(1,"W without a matching accepted AW");
          write_left[m]--;
        end
        if (mp[m].bvalid && driver_req[m].bready) begin
          if (active[m] != 1 || active_read[m] || write_left[m] != 0 || mp[m].b.id != accepted_aw[m].id)
            $fatal(1,"Unexpected/early B or incorrect BID");
          active[m] = 0;
          writes++;
          write_latency_sum += cycle-accepted_cycle[m];
        end
        if (mp[m].rvalid && driver_req[m].rready) begin
          if (active[m] != 1 || !active_read[m] || read_left[m] <= 0 ||
              mp[m].r.id != accepted_ar[m].id || mp[m].r.last != (read_left[m] == 1))
            $fatal(1,"Unexpected R, incorrect RID, beat count or RLAST");
          read_left[m]--;
        end
        if (mp[m].rvalid && driver_req[m].rready && mp[m].r.last) begin
          active[m] = 0;
          reads++;
          read_latency_sum += cycle-accepted_cycle[m];
        end
      end
    end
    if (rst_n) for (int s=0;s<2;s++) begin
      if (driver_req[s].wvalid && mp[s].wready) beats_total++;
      if (mp[s].rvalid && driver_req[s].rready) beats_total++;
      if (sq[s].awvalid && !sp[s].awready) stall_aw++;
      if (sq[s].wvalid && !sp[s].wready) stall_w++;
      if (mp[s].bvalid && !driver_req[s].bready) stall_b++;
      if (sq[s].arvalid && !sp[s].arready) stall_ar++;
      if (mp[s].rvalid && !driver_req[s].rready) stall_r++;
      // Buffers decouple upstream/downstream handshakes. Compare against
      // the independently saved address accepted earlier, not live inputs.
      if (sq[s].awvalid && sp[s].awready) begin
        if (active[sq[s].aw.id[2]] != 1 ||
            sq[s].aw != {sq[s].aw.id[2],accepted_aw[sq[s].aw.id[2]]})
          $fatal(1,"Buffered AW payload mismatch");
        write_forwarded_m[sq[s].aw.id[2]]++;
      end
      if (sq[s].arvalid && sp[s].arready) begin
        if (active[sq[s].ar.id[2]] != 1 ||
            sq[s].ar != {sq[s].ar.id[2],accepted_ar[sq[s].ar.id[2]]})
          $fatal(1,"Buffered AR payload mismatch");
        read_forwarded_m[sq[s].ar.id[2]]++;
      end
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
    if (override_mask) mask=forced_mask;
    driver_req[m].w = {2'(id), data, mask, (beats == 1)};
    driver_req[m].wvalid = (early != 0);
    do @(posedge clk); while (!mp[m].awready);
    if (mp[m].wready) $fatal(1,"W accepted before registered AW");
    @(negedge clk);
    driver_req[m].awvalid = 0;
    driver_stage[m] = "write: W";
    for (int beat=0;beat<beats;beat++) begin
      if (beat != 0 || early == 0) begin
        if (!benchmark) repeat ($urandom_range(0,4)) @(negedge clk);
        data = {$urandom,$urandom,$urandom,$urandom};
        // Include deterministic zero/sparse/full byte-mask cases.
        case (index % 3)
          0: mask = 16'h0000;
          1: mask = 16'h8001;
          default: mask = 16'hffff;
        endcase
        if (override_mask) mask=forced_mask;
        driver_req[m].w = {2'(id),data,mask,(beat == beats-1)};
      end
      driver_req[m].wvalid = 1;
      do @(posedge clk); while (!mp[m].wready);
      for (int b=0;b<16;b++) if (mask[b]) expected[s][index+beat][8*b+:8] = data[8*b+:8];
      @(negedge clk);
      driver_req[m].wvalid = 0;
    end
    if (!benchmark) repeat (5) @(negedge clk);
    driver_req[m].bready = 1;
    driver_stage[m] = "write: B";
    do @(posedge clk); while (!mp[m].bvalid);
    if (mp[m].b.id != 2'(id) || mp[m].b.resp != ((id & 1) != 0 ? RESP_SLVERR : RESP_OKAY))
      $fatal(1,"B ID/response mismatch");
    @(negedge clk);
    driver_req[m].bready = 0;
  endtask

  task automatic sustained_direction_ties;
    int ac,rc,order,completed;
    bit take_aw,take_ar,take_w;
    reset_fabric();
    ac=0; rc=0; order=0; completed=0;
    @(negedge clk);
    driver_req[0].aw=address(0,3000,1,0); driver_req[0].awvalid=1;
    driver_req[0].ar=address(1,3000,1,0); driver_req[0].arvalid=1;
    driver_req[0].bready=1; driver_req[0].rready=1;
    while (completed < 12) begin
      @(posedge clk);
      take_aw=driver_req[0].awvalid && mp[0].awready;
      take_ar=driver_req[0].arvalid && mp[0].arready;
      take_w=driver_req[0].wvalid && mp[0].wready;
      if (take_aw) begin
        if (order%2 != 0) $fatal(1,"Read starved under sustained ties");
        ac++; order++;
      end
      if (take_ar) begin
        if (order%2 != 1) $fatal(1,"Write starved under sustained ties");
        rc++; order++;
      end
      if ((mp[0].bvalid && driver_req[0].bready) ||
          (mp[0].rvalid && driver_req[0].rready && mp[0].r.last)) completed++;
      @(negedge clk);
      if (take_aw) begin
        driver_req[0].w={2'd0,128'd0,16'd0,1'b1}; driver_req[0].wvalid=1;
        if (ac == 6) driver_req[0].awvalid=0;
      end
      if (take_ar && rc == 6) driver_req[0].arvalid=0;
      if (take_w) driver_req[0].wvalid=0;
    end
    driver_req[0].bready=0; driver_req[0].rready=0;
    if (ac != 6 || rc != 6) $fatal(1,"Incomplete sustained-tie test");
    $display("FAIR PASS: 6 reads and 6 writes alternate under sustained direction requests");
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
      if (!benchmark) repeat (5) @(negedge clk);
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

  task automatic error_tx(input int m, direction, bad);
    m_a_t a;
    logic [1:0] response;
    int old_forwarded, beats;
    a=address(0,4,1,m+1);
    case (bad)
      0: a.addr=32'h0002_0000;
      1: a.addr=32'h0000_0001;
      2: a.size=3'd3;
      3: a.burst=2'd0;
      // 16 beats from page offset F10 would end past the 4 KiB page.
      4: begin a.addr=32'h0000_0f10; a.len=4'd15; end
      5: begin a.addr=32'h0000_0ff0; a.len=1; end
      6: begin a.addr=32'h0000_fff0; a.len=1; end
      7: begin a.addr=32'hffff_fff0; a.len=1; end
      8: a.burst=2'd2;
      default: begin a.addr=32'h0002_0000; a.len=4'(bad-100); end
    endcase
    beats=int'(a.len)+1;
    response=(bad == 0 || bad == 7 || bad >= 100) ? RESP_DECERR : RESP_SLVERR;
    old_forwarded=direction == 0 ? write_forwarded_m[m] : read_forwarded_m[m];
    @(negedge clk);
    if (direction == 0) begin
      driver_req[m].aw=a; driver_req[m].awvalid=1;
      do @(posedge clk); while (!mp[m].awready);
      @(negedge clk); driver_req[m].awvalid=0;
      if (mp[m].bvalid) $fatal(1,"Error B before W drain");
      for (int beat=0;beat<beats;beat++) begin
        driver_req[m].w={a.id,128'hfeed,16'hffff,(beat == beats-1)};
        driver_req[m].wvalid=1;
        do @(posedge clk); while (!mp[m].wready);
        @(negedge clk); driver_req[m].wvalid=0;
        if (beat < beats-1 && mp[m].bvalid) $fatal(1,"Error B before all W beats");
      end
      repeat (4) @(negedge clk);
      driver_req[m].bready=1;
      do @(posedge clk); while (!mp[m].bvalid);
      if (mp[m].b != {a.id,response}) $fatal(1,"Incorrect error B");
      @(negedge clk); driver_req[m].bready=0;
    end else begin
      driver_req[m].ar=a; driver_req[m].arvalid=1;
      do @(posedge clk); while (!mp[m].arready);
      @(negedge clk); driver_req[m].arvalid=0;
      for (int beat=0;beat<beats;beat++) begin
        repeat (2) @(negedge clk);
        driver_req[m].rready=1;
        do @(posedge clk); while (!mp[m].rvalid);
        if (mp[m].r != {a.id,128'd0,response,(beat == beats-1)}) $fatal(1,"Incorrect error R beat");
        @(negedge clk); driver_req[m].rready=0;
      end
    end
    if ((direction == 0 ? write_forwarded_m[m] : read_forwarded_m[m]) != old_forwarded)
      $fatal(1,"Rejected request reached a real slave");
  endtask

  task automatic fault_test;
    $display("INJECT fault=%0d: a matching AXI_PROTOCOL assertion must fire",fault);
    case (fault)
      1,2: begin
        send_aw(1);
        driver_req[0].w={fault == 1 ? 2'd1 : 2'd0,128'd0,16'd0,(fault != 2)};
        driver_req[0].wvalid=1;
      end
      3,6: begin
        bad_bid=(fault == 3); bad_bresp=(fault == 6);
        send_aw(1); send_w(1);
      end
      4,5,7: begin
        bad_rid=(fault == 4); bad_rlast=(fault == 5); bad_rresp=(fault == 7);
        send_ar(1);
      end
      default: $fatal(1,"Unknown fault selector");
    endcase
    repeat (100) @(negedge clk);
    $fatal(1,"FAULT_NOT_DETECTED");
  endtask

  task automatic bench_driver(input int m,s,beats);
    // Long bursts use their own 4 KiB page (indices 1024..1279) so no burst crosses it.
    int base;
    base = (beats > 2) ? 1024+m*128 : 1000+m*64;
    for (int n=0;n<16;n++) begin
      write_tx(m,s,base+2*n,beats,n%4,1);
      read_tx(m,s,base+2*n,beats,n%4);
    end
  endtask
  task automatic bench_case(input string name, input int mode,beats);
    int c,a,rl,wl,bt,rc,wc;
    reset_fabric();
    c=cycle; a=addresses; rl=read_latency_sum; wl=write_latency_sum;
    bt=beats_total; rc=reads; wc=writes;
    if (mode == 0) bench_driver(0,0,beats);
    else if (mode == 1) begin
      fork bench_driver(0,0,beats); bench_driver(1,1,beats); join
    end else begin
      fork bench_driver(0,0,beats); bench_driver(1,0,beats); join
    end
    $display("BENCH,%s,%0d,%0d,%0d,%0d,%0d,%0d,%0d",name,
      addresses-a,cycle-c,reads-rc,writes-wc,read_latency_sum-rl,write_latency_sum-wl,beats_total-bt);
  endtask

  initial begin
    clk=0; rst_n=0; seed=1; cycle=0;
    addresses=0; writes=0; reads=0;
    force_aw_stall=0; force_ar_stall=0;
    bad_bid=0; bad_rid=0; bad_rlast=0; bad_bresp=0; bad_rresp=0;
    override_mask=0; forced_mask=0;
    fault=0; benchmark=$test$plusargs("BENCH");
    read_latency_sum=0; write_latency_sum=0; beats_total=0;
    for (int m=0;m<2;m++) begin read_forwarded_m[m]=0; write_forwarded_m[m]=0; end
    if ($value$plusargs("FAULT=%d",fault)) begin end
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
    if (fault != 0) fault_test();
    if (benchmark) begin
      bench_case("single_master_1beat",0,1);
      bench_case("single_master_2beat",0,2);
      bench_case("parallel_slaves_2beat",1,2);
      bench_case("contended_slave_2beat",2,2);
      bench_case("single_master_16beat",0,16);
      bench_case("parallel_slaves_16beat",1,16);
      bench_case("contended_slave_16beat",2,16);
      $display("PASS deterministic benchmark");
      $finish;
    end
    // Reset prefers AW once; subsequent simultaneous requests alternate.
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
    @(negedge clk);
    driver_req[0].ar = address(0,16,1,1); driver_req[0].arvalid = 1;
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid = 0;
    repeat (5) @(negedge clk);
    driver_req[0].aw = address(1,20,1,0); driver_req[0].awvalid = 1;
    repeat (5) begin
      @(negedge clk);
      if (!sq[0].arvalid || mp[0].awready || sq[1].awvalid) $fatal(1,"Late AW preempted read");
    end
    force_ar_stall = 0;
    driver_req[0].rready = 1;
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
    // Explicitly cover all sixteen single-byte strobes and fixed mask patterns.
    override_mask=1;
    for (int mask_case=0;mask_case<21;mask_case++) begin
      if (mask_case < 16) forced_mask=16'h0001 << mask_case;
      else case (mask_case)
        16: forced_mask=16'h0000;
        17: forced_mask=16'hffff;
        18: forced_mask=16'haaaa;
        19: forced_mask=16'h5555;
        default: forced_mask=16'h8001;
      endcase
      write_tx(mask_case%2,mask_case%2,900+mask_case*2,2,mask_case%4,mask_case%2);
      read_tx(mask_case%2,mask_case%2,900+mask_case*2,2,mask_case%4);
    end
    override_mask=0;
    sustained_direction_ties();
    repeat (3) @(negedge clk);
    if (active[0] != 0 || active[1] != 0 || addresses != writes+reads) $fatal(1,"Lost transaction");
    if (stall_aw == 0 || stall_w == 0 || stall_b == 0 || stall_ar == 0 || stall_r == 0)
      $fatal(1,"Missing channel stall coverage");
    $display("TRAFFIC PASS addresses=%0d writes=%0d reads=%0d",addresses,writes,reads);
    $display("STALL COVERAGE AW=%0d W=%0d B=%0d AR=%0d R=%0d",stall_aw,stall_w,stall_b,stall_ar,stall_r);

    // Rejected requests complete through the error responder, with no real
    // slave traffic. Cover both directions and every declared AXI3 length.
    stage="error responder";
    for (int bad=0;bad<9;bad++) begin
      error_tx(0,0,bad);
      error_tx(1,1,bad);
    end
    for (int length=0;length<16;length++) begin
      error_tx(0,0,100+length);
      error_tx(1,1,100+length);
    end
    fork error_tx(0,0,0); traffic(1); join
    if (addresses != writes+reads) $fatal(1,"Error responder lost a transaction");
    $display("ERROR PASS addresses=%0d writes=%0d reads=%0d: lengths 1..16, no downstream error-request offers",
      addresses,writes,reads);

    // Successful bursts of every AXI3 length (placed after the count checkpoints
    // above so the frozen TRAFFIC/ERROR totals are unchanged).
    stage="long bursts";
    for (int m=0;m<2;m++) for (int s=0;s<2;s++)
      for (int beats=1;beats<=16;beats++) begin
        // Indices 1280+ form fresh pages per master; 16 beats * 16 B never cross one.
        write_tx(m,s,1280+m*256+(beats%8)*16,beats,beats%4,beats%2);
        read_tx(m,s,1280+m*256+(beats%8)*16,beats,beats%4);
      end
    // Both masters contend for one slave with 16-beat bursts, under random stalls.
    fork
      for (int n=0;n<6;n++) begin write_tx(0,0,1792+16*n,16,n%4,n%2); read_tx(0,0,1792+16*n,16,n%4); end
      for (int n=0;n<6;n++) begin write_tx(1,0,2048+16*n,16,n%4,n%2); read_tx(1,0,2048+16*n,16,n%4); end
    join
    // Legal page-boundary case: 16 beats ending exactly at page offset FFF.
    write_tx(0,1,240,16,1,0); read_tx(0,1,240,16,1);
    if (addresses != writes+reads) $fatal(1,"Long-burst stage lost a transaction");
    $display("LONG BURST PASS addresses=%0d: lengths 1..16 on every master/slave pair, contention, page edge",
      addresses);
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
    if (!benchmark) repeat (5) @(negedge clk);
    if (!mp[0].bvalid) $fatal(1,"Missing stalled B");
    reset_fabric();
    // Reset both an intermediate R and a final R held under backpressure.
    send_ar(2);
    do @(negedge clk); while (!mp[0].rvalid);
    reset_fabric();
    send_ar(1);
    do @(negedge clk); while (!mp[0].rvalid);
    reset_fabric();
    // Malformed-source tests run separately with +FAULT and must trigger
    // the matching protocol assertion; they are not normal successful traffic.
    write_tx(0,0,10,1,0,0); read_tx(0,0,10,1,0);
    $display("PASS seed=%0d cycles=%0d: data, IDs, strobes, bursts, stalls, admission, legality, reset",seed,cycle);
    $finish;
  end
endmodule
`default_nettype wire
