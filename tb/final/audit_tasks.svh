  // Reset must remove every buffered response and downstream offer. READY may
  // legitimately differ between profiles, so only stale traffic is forbidden.
  task automatic audit_reset_outputs;
    repeat(8) @(negedge clk);
    for(int p=0;p<2;p++)
      if(mp[p].bvalid || mp[p].rvalid || sq[p].awvalid || sq[p].arvalid || sq[p].wvalid)
        $fatal(1,"Stale traffic after coordinated reset");
  endtask

  // An internally rejected request must not block or corrupt the other lane.
  // Keep its response unconsumed long enough to distinguish shared and SPLIT.
  task automatic audit_error_hold(input int m,s,d);
    m_a_t a;
    m_b_t saved_b;
    m_r_t saved_r;
    int forwarded;
    bit normal_done;
    reset_fabric(); f_phase=300+m*4+s*2+d; normal_done=0;
    a=address(s,3600,2,2);
    forwarded=d ? read_forwarded_m[m]:write_forwarded_m[m];
    @(negedge clk);
    if(d) begin
      a.addr[0]=1'b1; // Mapped, unaligned: SLVERR with two zero read beats.
      driver_req[m].ar=a; driver_req[m].arvalid=1;
      do @(posedge clk); while(!mp[m].arready);
      @(negedge clk); driver_req[m].arvalid=0; driver_req[m].rready=1;
      do @(posedge clk); while(!mp[m].rvalid);
      if(mp[m].r!={2'd2,128'd0,RESP_SLVERR,1'b0}) $fatal(1,"Error first R mismatch");
      @(negedge clk); driver_req[m].rready=0;
      do @(negedge clk); while(!mp[m].rvalid);
      if(mp[m].r!={2'd2,128'd0,RESP_SLVERR,1'b1}) $fatal(1,"Error last R mismatch");
    end else begin
      a.addr=32'h00020000+32'(m*256); // Unmapped: drain W, then DECERR B.
      driver_req[m].aw=a; driver_req[m].awvalid=1;
      do @(posedge clk); while(!mp[m].awready);
      @(negedge clk); driver_req[m].awvalid=0;
      for(int b=0;b<2;b++) begin
        driver_req[m].w={2'd2,128'(b+1),16'hffff,(b==1)}; driver_req[m].wvalid=1;
        do @(posedge clk); while(!mp[m].wready);
        if(mp[m].bvalid) $fatal(1,"Error B before W drain");
        @(negedge clk); driver_req[m].wvalid=0;
      end
      do @(negedge clk); while(!mp[m].bvalid);
      if(mp[m].b!={2'd2,RESP_DECERR}) $fatal(1,"Error B mismatch");
    end
    saved_b=mp[m].b; saved_r=mp[m].r;
    fork
      begin
        if(d) final_write(m,s,3700,1,0,20);
        else final_read(m,s,3800,1,0);
        normal_done=1;
      end
      begin
        repeat(40) begin
          @(negedge clk);
          if(d ? (!mp[m].rvalid || mp[m].r!==saved_r):(!mp[m].bvalid || mp[m].b!==saved_b))
            $fatal(1,"Held error response changed");
          if((d ? read_forwarded_m[m]:write_forwarded_m[m])!=forwarded)
            $fatal(1,"Rejected address reached a real slave");
        end
        if(normal_done!=ARCH_SPLIT_RW) $fatal(1,"Error/normal lane progress mismatch");
        if(d) driver_req[m].rready=1; else driver_req[m].bready=1;
        @(posedge clk); @(negedge clk);
        if(d) driver_req[m].rready=0; else driver_req[m].bready=0;
      end
    join
    $display("AUDIT_ERROR_HOLD,%0d,%0d,%0d",m,s,d);
  endtask

  // Prove EARLY release through a second downstream address, then reset with
  // the original upstream response still buffered. Both accepted requests abort.
  task automatic audit_early_reset(input int m,s,d);
    m_b_t saved_b;
    m_r_t saved_r;
    int forwarded;
    reset_fabric(); f_phase=400+m*4+s*2+d;
    if(d) final_ar(m,s,3900+m*4,1,2);
    else begin
      final_aw(m,s,3900+m*4,1,2);
      final_w(m,s,3900+m*4,1,2,17,1);
    end
    do @(negedge clk); while(d ? !mp[m].rvalid:!mp[m].bvalid);
    saved_b=mp[m].b; saved_r=mp[m].r;
    forwarded=d ? read_forwarded_m[1-m]:write_forwarded_m[1-m];
    if(d) final_ar(1-m,s,3910,1,0);
    else final_aw(1-m,s,3910,1,0);
    do begin
      @(negedge clk);
      if(d ? (!mp[m].rvalid || mp[m].r!==saved_r):(!mp[m].bvalid || mp[m].b!==saved_b))
        $fatal(1,"Old response changed during early release");
    end while((d ? read_forwarded_m[1-m]:write_forwarded_m[1-m])==forwarded);
    if((d ? read_forwarded_m[1-m]:write_forwarded_m[1-m])!=forwarded+1 ||
       !f_live[m][d] || !f_live[1-m][d]) $fatal(1,"Early reset state was not reached");
    repeat(5) @(negedge clk);
    if(d ? (!mp[m].rvalid || mp[m].r!==saved_r):(!mp[m].bvalid || mp[m].b!==saved_b))
      $fatal(1,"Held response overwritten before reset");
    reset_fabric(); audit_reset_outputs();
    final_write(m,s,3980+m*4,1,0,17); final_read(m,s,3980+m*4,1,0);
    final_write(1-m,1-s,3980+(1-m)*4,1,0,17); final_read(1-m,1-s,3980+(1-m)*4,1,0);
    $display("AUDIT_EARLY_RESET,%0d,%0d,%0d",m,s,d);
  endtask

  // Cancel a not-yet-accepted offer separately from its accepted predecessor.
  // This prevents an offered request from being disguised as a lost completion.
  task automatic audit_pending_reset(input int d);
    int cancelled;
    reset_fabric(); f_phase=450+d;
    if(d) final_ar(d,0,3920,1,0);
    else begin final_aw(d,0,3920,1,0); final_w(d,0,3920,1,0,17,1); end
    do @(negedge clk); while(d ? !mp[d].rvalid:!mp[d].bvalid);
    cancelled=f_cancelled_offers[d][d];
    if(d) begin driver_req[d].ar=address(1,3930,1,2); driver_req[d].arvalid=1; end
    else begin driver_req[d].aw=address(1,3930,1,2); driver_req[d].awvalid=1; end
    repeat(8) begin
      @(negedge clk);
      if(d ? mp[d].arready:mp[d].awready) $fatal(1,"Pending reset address accepted too soon");
    end
    reset_fabric(); audit_reset_outputs();
    if(f_cancelled_offers[d][d]!=cancelled+1) $fatal(1,"Pending offer cancellation missing");
    final_write(d,1,3940,1,0,17); final_read(d,1,3940,1,0);
    $display("AUDIT_PENDING_RESET,%0d",d);
  endtask

  // A nonresponding endpoint is outside the bounded fairness assumption.
  // Keep it blocked beyond 512 cycles while a different endpoint still works.
  task automatic audit_unbounded_endpoint;
    bit other_done;
    reset_fabric(); f_phase=500; other_done=0;
    force_aw_stall=1; repeat(3) @(negedge clk);
    final_aw(0,0,3950,1,0);
    do @(negedge clk); while(!sq[0].awvalid);
    fork
      begin final_read(1,1,3960,1,0); other_done=1; end
      begin repeat(600) @(negedge clk); end
    join
    if(!other_done || !f_live[0][0]) $fatal(1,"Unbounded endpoint test did not reach its intended state");
    reset_fabric(); force_aw_stall=0; audit_reset_outputs();
    final_write(0,0,3950,1,0,17); final_read(0,0,3950,1,0);
    $display("AUDIT_UNBOUNDED_ENDPOINT,600");
  endtask

  task automatic final_audit;
    benchmark=1; f_stress=0; stage="final audit directed cases";
    for(int m=0;m<2;m++) for(int s=0;s<2;s++) for(int d=0;d<2;d++) begin
      audit_error_hold(m,s,d);
      if(ARCH_EARLY_RELEASE) audit_early_reset(m,s,d);
    end
    for(int d=0;d<2;d++) audit_pending_reset(d);
    audit_unbounded_endpoint();
  endtask
