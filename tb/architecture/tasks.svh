  // These streams use disjoint address ranges: no unspecified cross-direction
  // ordering or same-address read/write race is assumed by the expected data.
  task automatic arch_wstream(input int m,s,beats,count);
    for (int n=0;n<count;n++) write_tx(m,s,256+m*512+n*2,beats,n%4,n%2);
  endtask
  task automatic arch_rstream(input int m,s,beats,count);
    for (int n=0;n<count;n++) read_tx(m,s,2048+m*512+n*2,beats,n%4);
  endtask
  task automatic arch_pipe_writer(input int m,s,count);
    int accepted;
    accepted=0;
    fork
      begin
        @(negedge clk); driver_req[m].awvalid=1;
        for(int n=0;n<count;n++) begin
          driver_req[m].aw=address(s,1024+m*256+n*2,2,n%4);
          do @(posedge clk); while(!mp[m].awready);
          accepted++; @(negedge clk);
        end
        driver_req[m].awvalid=0;
      end
      begin
        logic [127:0] data;
        logic [15:0] mask;
        for(int n=0;n<count;n++) begin
          wait(accepted>n); @(negedge clk);
          for(int beat=0;beat<2;beat++) begin
            data={32'(m),32'(n),32'(beat),32'(n*17+beat)};
            mask=(n%2==0)?16'hffff:16'h8001;
            driver_req[m].w={2'(n%4),data,mask,(beat==1)}; driver_req[m].wvalid=1;
            do @(posedge clk); while(!mp[m].wready);
            for(int b=0;b<16;b++) if(mask[b]) expected[s][1024+m*256+n*2+beat][8*b+:8]=data[8*b+:8];
            @(negedge clk); driver_req[m].wvalid=0;
          end
        end
      end
      begin
        @(negedge clk); driver_req[m].bready=1;
        for(int n=0;n<count;n++) begin
          do @(posedge clk); while(!mp[m].bvalid);
          if(mp[m].b.id!=2'(n%4) || mp[m].b.resp!=((n%2)?RESP_SLVERR:RESP_OKAY))
            $fatal(1,"Pipelined B mismatch");
        end
        @(negedge clk); driver_req[m].bready=0;
      end
    join
  endtask
  task automatic arch_pipe_reader(input int m,s,count);
    fork
      begin
        @(negedge clk); driver_req[m].arvalid=1;
        for(int n=0;n<count;n++) begin
          driver_req[m].ar=address(s,2048+m*512+n*2,2,n%4);
          do @(posedge clk); while(!mp[m].arready);
          @(negedge clk);
        end
        driver_req[m].arvalid=0;
      end
      begin
        @(negedge clk); driver_req[m].rready=1;
        for(int n=0;n<count;n++) for(int beat=0;beat<2;beat++) begin
          do @(posedge clk); while(!mp[m].rvalid);
          if(mp[m].r.id!=2'(n%4) || mp[m].r.data!==expected[s][2048+m*512+n*2+beat] ||
             mp[m].r.resp!=((n%2)?RESP_DECERR:RESP_OKAY) || mp[m].r.last!=(beat==1))
            $fatal(1,"Pipelined R mismatch");
        end
        @(negedge clk); driver_req[m].rready=0;
      end
    join
  endtask
  task automatic arch_bench(input string name,input int mode);
    int c,a,rl,wl,bt,rc,wc,ov,re,we;
    reset_fabric(); c=cycle; a=addresses; rl=read_latency_sum;
    wl=write_latency_sum; bt=beats_total; rc=reads; wc=writes; ov=arch_overlap_cycles;
    re=arch_read_e2e_sum; we=arch_write_e2e_sum;
    if (mode==0) begin
      fork arch_wstream(0,0,2,24); arch_rstream(0,1,2,24); join
    end else if (mode==1) begin
      fork arch_wstream(0,0,2,24); arch_rstream(0,0,2,24); join
    end else if (mode==2) begin
      fork arch_wstream(0,0,2,24); arch_rstream(0,1,2,24);
           arch_wstream(1,1,2,24); arch_rstream(1,0,2,24); join
    end else if(mode==3) begin
      fork arch_wstream(0,0,2,24); arch_rstream(0,0,2,24);
           arch_wstream(1,0,2,24); arch_rstream(1,0,2,24); join
    end else if(mode==4) arch_pipe_writer(0,0,24);
    else if(mode==5) arch_pipe_reader(0,0,24);
    else if(mode==6) begin
      fork arch_pipe_writer(0,0,24); arch_pipe_writer(1,0,24); join
    end else if(mode==7) begin
      fork arch_pipe_reader(0,0,24); arch_pipe_reader(1,0,24); join
    end else begin
      fork arch_pipe_writer(0,0,24); arch_pipe_reader(0,0,24);
           arch_pipe_writer(1,0,24); arch_pipe_reader(1,0,24); join
    end
    $display("ARCH_BENCH,%s,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",name,
      addresses-a,cycle-c,reads-rc,writes-wc,read_latency_sum-rl,
      write_latency_sum-wl,beats_total-bt,arch_overlap_cycles-ov,arch_read_e2e_sum-re,arch_write_e2e_sum-we);
  endtask

  task automatic arch_hold_read;
    // Hold a completed response in M0's register while M1 targets the same slave.
    @(negedge clk);
    driver_req[0].ar=address(0,3200,1,0); driver_req[0].arvalid=1;
    do @(posedge clk); while (!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid=0;
    wait (mp[0].rvalid);
    if (mp[0].r.data!==expected[0][3200] || mp[0].r.resp!=RESP_OKAY || !mp[0].r.last)
      $fatal(1,"Held R data mismatch");
    repeat (40) @(negedge clk);
    driver_req[0].rready=1;
    @(posedge clk); @(negedge clk); driver_req[0].rready=0;
  endtask
  task automatic arch_hold_write;
    send_aw(1);
    driver_req[0].w={2'd0,128'hcafefeed,16'h8001,1'b1}; driver_req[0].wvalid=1;
    do @(posedge clk); while (!mp[0].wready);
    expected[0][32][7:0]=8'hed; expected[0][32][127:120]=8'd0;
    @(negedge clk); driver_req[0].wvalid=0;
    wait (mp[0].bvalid);
    if (mp[0].b.id!=0 || mp[0].b.resp!=RESP_OKAY) $fatal(1,"Held B mismatch");
    repeat (40) @(negedge clk);
    driver_req[0].bready=1;
    @(posedge clk); @(negedge clk); driver_req[0].bready=0;
  endtask
  task automatic arch_release_test(input bit is_read);
    int first_done,other_done,start_cycle;
    reset_fabric(); first_done=0; other_done=0; start_cycle=cycle;
    if (is_read) begin
      fork
        begin arch_hold_read(); first_done=cycle; end
        begin wait(mp[0].rvalid); read_tx(1,0,3300,1,2); other_done=cycle; end
      join
    end else begin
      fork
        begin arch_hold_write(); first_done=cycle; end
        begin wait(mp[0].bvalid); write_tx(1,0,3300,1,2,1); other_done=cycle; end
      join
      read_tx(0,0,32,1,0);
    end
    if (ARCH_EARLY_RELEASE && other_done>=first_done)
      $fatal(1,"Buffered response unnecessarily blocked competing master");
    if (!ARCH_EARLY_RELEASE && other_done<first_done)
      $fatal(1,"Reference ownership released prematurely");
    $display("ARCH_HOL,%s,%0d,%0d",is_read?"read":"write",first_done-start_cycle,other_done-start_cycle);
  endtask

  task automatic arch_capacity_test;
    // A second request in the same direction must not overwrite a held R.
    reset_fabric(); send_ar(1); wait(mp[0].rvalid);
    @(negedge clk); driver_req[0].ar=address(0,34,1,0); driver_req[0].arvalid=1;
    repeat(10) begin @(negedge clk); if(mp[0].arready) $fatal(1,"Second read accepted while response held"); end
    driver_req[0].rready=1;
    @(posedge clk); @(negedge clk); driver_req[0].rready=0;
    do @(posedge clk); while(!mp[0].arready);
    @(negedge clk); driver_req[0].arvalid=0; driver_req[0].rready=1;
    do @(posedge clk); while(!mp[0].rvalid);
    if(mp[0].r.data!==expected[0][34] || mp[0].r.resp!=RESP_OKAY || !mp[0].r.last)
      $fatal(1,"Queued read mismatch");
    @(negedge clk); driver_req[0].rready=0;
  endtask
