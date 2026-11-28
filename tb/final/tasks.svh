  // Deterministic source data and masks are independent of acceptance timing.
  function automatic logic [15:0] final_mask(input int k);
    if(k<16) return 16'h1<<k;
    case(k)
      16:return 16'h0000;
      17:return 16'hffff;
      18:return 16'haaaa;
      19:return 16'h5555;
      default:return 16'h8001;
    endcase
  endfunction

  // Split AW/W helpers allow response buffers and partial writes to be held.
  task automatic final_aw(input int m,s,index,beats,id);
    @(negedge clk);
    driver_req[m].aw=address(s,index,beats,id); driver_req[m].awvalid=1;
    do @(posedge clk); while(!mp[m].awready);
    @(negedge clk); driver_req[m].awvalid=0;
  endtask
  task automatic final_w(input int m,s,index,beats,id,k,limit);
    logic [127:0] data;
    logic [15:0] mask;
    for(int b=0;b<limit;b++) begin
      if(f_stress) repeat(final_delay(m,s,4,index,b,3)) @(negedge clk);
      data={32'(index),32'(m*17+s),32'(id),32'(b+seed)}; mask=final_mask(k);
      driver_req[m].w={2'(id),data,mask,(b==beats-1)}; driver_req[m].wvalid=1;
      do @(posedge clk); while(!mp[m].wready);
      // Reference bytes update from upstream intent, independently of the slave model.
      for(int lane=0;lane<16;lane++) if(mask[lane]) expected[s][index+b][8*lane+:8]=data[8*lane+:8];
      @(negedge clk); driver_req[m].wvalid=0;
    end
  endtask
  task automatic final_b(input int m,id);
    driver_req[m].bready=1;
    do @(posedge clk); while(!mp[m].bvalid);
    if(mp[m].b.id!=2'(id) || mp[m].b.resp!=(id%2 ? RESP_SLVERR:RESP_OKAY))
      $fatal(1,"Final B payload mismatch");
    @(negedge clk); driver_req[m].bready=0;
  endtask
  task automatic final_write(input int m,s,index,beats,id,k);
    final_aw(m,s,index,beats,id);
    final_w(m,s,index,beats,id,k,beats);
    if(f_stress) repeat(final_delay(m,s,5,index,0,4)) @(negedge clk);
    final_b(m,id);
  endtask
  task automatic final_ar(input int m,s,index,beats,id);
    @(negedge clk);
    driver_req[m].ar=address(s,index,beats,id); driver_req[m].arvalid=1;
    do @(posedge clk); while(!mp[m].arready);
    @(negedge clk); driver_req[m].arvalid=0;
  endtask
  task automatic final_r(input int m,s,index,beats,id);
    for(int b=0;b<beats;b++) begin
      if(f_stress) repeat(final_delay(m,s,6,index,b,4)) @(negedge clk);
      driver_req[m].rready=1;
      do @(posedge clk); while(!mp[m].rvalid);
      if(mp[m].r.id!=2'(id) || mp[m].r.resp!=(id%2 ? RESP_DECERR:RESP_OKAY) ||
         mp[m].r.last!=(b==beats-1) || mp[m].r.data!==expected[s][index+b])
        $fatal(1,"Final byte reference mismatch m=%0d s=%0d index=%0d beat=%0d",m,s,index,b);
      @(negedge clk); driver_req[m].rready=0;
    end
  endtask
  task automatic final_read(input int m,s,index,beats,id);
    final_ar(m,s,index,beats,id); final_r(m,s,index,beats,id);
  endtask

  // Hold the last upstream response while the other master requests the same slave.
  task automatic final_hold(input int m,s,d,beats);
    int competitor_done,held_done,forwarded;
    m_b_t saved_b;
    m_r_t saved_r;
    reset_fabric(); competitor_done=0; held_done=0;
    if(d) begin
      final_ar(m,s,3000+m*4,beats,2);
      if(beats==2) begin
        driver_req[m].rready=1;
        do @(posedge clk); while(!mp[m].rvalid);
        if(mp[m].r.last || mp[m].r.data!==expected[s][3000+m*4]) $fatal(1,"First held-read beat mismatch");
        @(negedge clk); driver_req[m].rready=0;
      end
    end
    else begin final_aw(m,s,3000+m*4,beats,2); final_w(m,s,3000+m*4,beats,2,20,beats); end
    do @(negedge clk); while(d ? !mp[m].rvalid : !mp[m].bvalid);
    saved_b=mp[m].b; saved_r=mp[m].r;
    forwarded=d ? read_forwarded_m[m] : write_forwarded_m[m];
    fork
      begin
        repeat(64) begin
          @(negedge clk);
          if(d ? (!mp[m].rvalid || mp[m].r!==saved_r) : (!mp[m].bvalid || mp[m].b!==saved_b))
            $fatal(1,"Held response overwritten");
          if((d ? read_forwarded_m[m]:write_forwarded_m[m])!=forwarded)
            $fatal(1,"Stale address reissued");
        end
        if(d) final_r(m,s,3000+m*4+beats-1,1,2); else final_b(m,2);
        held_done=cycle;
      end
      begin
        if(d) final_read(1-m,s,3100+(1-m)*4,1,0);
        else final_write(1-m,s,3100+(1-m)*4,1,0,17);
        competitor_done=cycle;
      end
    join
    if(ARCH_EARLY_RELEASE ? competitor_done>=held_done : competitor_done<held_done)
      $fatal(1,"Slave release contract mismatch");
    $display("FINAL_HOLD,%0d,%0d,%0d,%0d,%0d,%0d",m,s,d,beats,held_done,competitor_done);
  endtask

  // Present a second same-direction address while the first response is held.
  task automatic final_capacity(input int m,s,d);
    reset_fabric();
    if(d) final_ar(m,s,3200,1,0);
    else begin final_aw(m,s,3200,1,0); final_w(m,s,3200,1,0,17,1); end
    do @(negedge clk); while(d ? !mp[m].rvalid:!mp[m].bvalid);
    if(d) begin driver_req[m].ar=address(1-s,3210,1,2); driver_req[m].arvalid=1; end
    else begin driver_req[m].aw=address(1-s,3210,1,2); driver_req[m].awvalid=1; end
    repeat(12) begin
      @(negedge clk);
      if(d ? mp[m].arready:mp[m].awready) $fatal(1,"Same-direction second address accepted early");
    end
    if(d) final_r(m,s,3200,1,0); else final_b(m,0);
    do @(posedge clk); while(d ? !mp[m].arready:!mp[m].awready);
    @(negedge clk);
    if(d) begin driver_req[m].arvalid=0; final_r(m,1-s,3210,1,2); end
    else begin driver_req[m].awvalid=0; final_w(m,1-s,3210,1,2,20,1); final_b(m,2); end
    $display("FINAL_CAPACITY,%0d,%0d,%0d",m,s,d);
  endtask

  // Opposite-direction progress while a response is blocked distinguishes SPLIT.
  task automatic final_opposite(input int m,s,d,different);
    bit other_done;
    reset_fabric(); other_done=0;
    if(d) final_ar(m,s,3600,1,0);
    else begin final_aw(m,s,3600,1,0); final_w(m,s,3600,1,0,17,1); end
    do @(negedge clk); while(d ? !mp[m].rvalid:!mp[m].bvalid);
    fork
      begin
        if(d) final_write(m,s^different,3700,2,0,20);
        else final_read(m,s^different,3800,2,0);
        other_done=1;
      end
      begin
        repeat(40) @(negedge clk);
        if(other_done!=ARCH_SPLIT_RW) $fatal(1,"Opposite-direction capacity/progress mismatch");
        if(d) final_r(m,s,3600,1,0); else final_b(m,0);
      end
    join
    $display("FINAL_OPPOSITE,%0d,%0d,%0d,%0d",m,s,d,different);
  endtask

  // Align a final downstream capture with the other master's upstream completion.
  // Different slaves work in every profile; same-slave overlap requires EARLY.
  task automatic final_boundary(input int s,d,same_slave);
    int other_s;
    reset_fabric(); other_s=same_slave ? s:1-s;
    if(d) final_ar(0,s,3900,1,0);
    else begin final_aw(0,s,3900,1,0); final_w(0,s,3900,1,0,17,1); end
    do @(negedge clk); while(d ? !mp[0].rvalid:!mp[0].bvalid);
    if(d) final_ar(1,other_s,3910,1,2);
    else begin final_aw(1,other_s,3910,1,2); final_w(1,other_s,3910,1,2,20,1); end
    do @(negedge clk); while(d ? !(sp[other_s].rvalid && sq[other_s].rready && sp[other_s].r.last):
                                             !(sp[other_s].bvalid && sq[other_s].bready));
    // Starting READY now makes the next edge perform both events together.
    if(d) final_r(0,s,3900,1,0); else final_b(0,0);
    if(d) final_r(1,other_s,3910,1,2); else final_b(1,2);
    $display("FINAL_BOUNDARY,%0d,%0d,%0d",s,d,same_slave);
  endtask

  // Reset only after observing the requested phase, then prove recovery.
  task automatic final_reset_case(input int p);
    reset_fabric(); f_phase=100+p;
    case(p)
      0:begin
        force_aw_stall=1; repeat(3) @(negedge clk);
        final_aw(0,0,3300,2,0);
        do @(negedge clk); while(!sq[0].awvalid);
      end
      1:begin
        force_ar_stall=1; repeat(3) @(negedge clk);
        final_ar(1,1,3300,2,0);
        do @(negedge clk); while(!sq[1].arvalid);
      end
      2:begin final_aw(0,0,3300,2,0); final_w(0,0,3300,2,0,17,1); end
      3:begin
        final_aw(0,1,3300,1,0); final_w(0,1,3300,1,0,17,1);
        do @(negedge clk); while(!mp[0].bvalid);
      end
      4,5:begin
        final_ar(1,0,3300,p==4 ? 2:1,0);
        do @(negedge clk); while(!mp[1].rvalid);
      end
      6:begin
        if(ARCH_SPLIT_RW) begin
          fork final_aw(0,0,3300,2,0); final_ar(0,1,3400,2,2); join
          if(!f_live[0][0] || !f_live[0][1]) $fatal(1,"Split reset phase not reached");
        end
      end
    endcase
    if(p!=6 || ARCH_SPLIT_RW) $display("FINAL_RESET,%0d",p);
    reset_fabric(); force_aw_stall=0; force_ar_stall=0;
    repeat(8) @(negedge clk);
    if(mp[0].bvalid || mp[1].bvalid || mp[0].rvalid || mp[1].rvalid)
      $fatal(1,"Stale response after reset");
    final_write(0,1,3500,2,0,17); final_read(0,1,3500,2,0);
  endtask

  task automatic final_stream(input int m,s,d,count);
    for(int n=0;n<count;n++) begin
      // Read and write ranges are disjoint; no extra cross-channel ordering is assumed.
      if(d) final_read(m,s,2048+m*256+2*n,1+n%2,n%4);
      else final_write(m,s,1024+m*256+2*n,1+n%2,n%4,n%21);
    end
  endtask

  task automatic final_test;
    benchmark=1; stage="final directed";
    // Every master/slave/local-ID/length has every requested WSTRB pattern.
    for(int m=0;m<2;m++) for(int s=0;s<2;s++) for(int id=0;id<4;id++)
      for(int beats=1;beats<=2;beats++) for(int k=0;k<21;k++) begin
        final_write(m,s,512+id*4,beats,id,k);
        // final_write returns only after B handshake: dependent AR is ordered.
        final_read(m,s,512+id*4,beats,id);
        $display("FINAL_MATRIX,%0d,%0d,%0d,%0d,%0d",m,s,id,beats,k);
      end
    for(int m=0;m<2;m++) for(int s=0;s<2;s++) for(int d=0;d<2;d++) begin
      for(int beats=1;beats<=2;beats++) final_hold(m,s,d,beats);
      final_capacity(m,s,d);
      for(int different=0;different<2;different++) final_opposite(m,s,d,different);
    end
    for(int s=0;s<2;s++) for(int d=0;d<2;d++) begin
      final_boundary(s,d,0);
      if(ARCH_EARLY_RELEASE) final_boundary(s,d,1);
    end
    for(int p=0;p<7;p++) final_reset_case(p);
    for(int m=0;m<2;m++) for(int s=0;s<2;s++) begin
      reset_fabric();
      fork final_stream(m,s,0,8); final_stream(m,s,1,8); join
      // One direction's internal error responder must not corrupt the other.
      fork error_tx(m,0,0); final_read(m,s,2800,2,0); join
      fork error_tx(m,1,1); final_write(m,s,2900,2,0,20); join
    end
    benchmark=0; f_stress=1; stage="bounded independent-channel stress";
    for(int s=0;s<2;s++) begin
      f_phase=200+s; reset_fabric();
      fork final_stream(0,s,0,40); final_stream(0,s,1,40);
           final_stream(1,s,0,40); final_stream(1,s,1,40); join
    end
    f_stress=0;
    final_audit();
    if(f_accepted!=f_completed+f_aborted) $fatal(1,"Unaccounted final transaction");
    for(int m=0;m<2;m++) for(int d=0;d<2;d++) begin
      if(f_live[m][d] || f_lane_accepted[m][d]!=f_lane_completed[m][d]+f_lane_aborted[m][d])
        $fatal(1,"Unaccounted per-master/direction transaction");
      $display("FINAL_LANE_COUNTS,%0d,%0d,%0d,%0d,%0d,%0d",m,d,f_lane_accepted[m][d],
        f_lane_completed[m][d],f_lane_aborted[m][d],f_cancelled_offers[m][d]);
    end
    $display("FINAL_COUNTS,%0d,%0d,%0d,%0d,%0d,%0d",f_accepted,f_completed,f_aborted,f_read_beats,f_write_beats,f_useful_bytes);
    $display("PASS final directed seed=%0d profile=%0d",seed,ARCH_PROFILE); $finish;
  endtask

  task automatic final_bench;
    int c,ac,co,rb0,wb0,ub0;
    benchmark=1;
    for(int s=0;s<2;s++) for(int a=2048;a<4096;a++) begin
      memory[s][a]={32'(s),32'(a),32'(s^a),32'(a*17)}; expected[s][a]=memory[s][a];
    end
    // The same workloads run on all four designs with continuous legal offers.
    for(int mode=0;mode<7;mode++) begin
      reset_fabric(); f_phase=mode;
      c=cycle; ac=f_accepted; co=f_completed;
      rb0=f_read_beats; wb0=f_write_beats; ub0=f_useful_bytes;
      case(mode)
        0:final_stream(0,0,1,24);
        1:final_stream(0,0,0,24);
        2:begin fork final_stream(0,0,0,24); final_stream(0,1,1,24); join end
        3:begin fork final_stream(0,0,0,24); final_stream(0,0,1,24); join end
        4:begin fork final_stream(0,0,0,24); final_stream(0,0,1,24);
                     final_stream(1,0,0,24); final_stream(1,0,1,24); join end
        5:begin fork arch_pipe_writer(0,0,24); arch_pipe_reader(0,0,24);
                     arch_pipe_writer(1,0,24); arch_pipe_reader(1,0,24); join end
        6:begin
          f_stress=1; benchmark=0;
          fork final_stream(0,0,0,24); final_stream(0,0,1,24);
               final_stream(1,0,0,24); final_stream(1,0,1,24); join
          f_stress=0; benchmark=1;
        end
      endcase
      if(f_accepted-ac!=f_completed-co) $fatal(1,"Benchmark lost transaction");
      $display("FINAL_BENCH,%0d,%0d,%0d,%0d,%0d,%0d,%0d",mode,cycle-c,f_accepted-ac,f_read_beats-rb0,f_write_beats-wb0,f_useful_bytes-ub0,f_completed-co);
    end
    $display("PASS final benchmark"); $finish;
  endtask
