    arch_overlap_cycles=0; arch_peak_live=0;
    arch_read_e2e_sum=0; arch_write_e2e_sum=0;
    for(int s=0;s<2;s++) for(int a=2048;a<4096;a++) begin
      memory[s][a]={32'(s),32'(a),32'(s^a),32'(a*17)};
      expected[s][a]=memory[s][a];
    end
    if ($test$plusargs("ARCH_BENCH")) begin
      arch_bench("one_master_cross_slaves",0);
      arch_bench("one_master_same_slave",1);
      arch_bench("two_masters_cross_slaves",2);
      arch_bench("two_masters_one_slave",3);
      arch_bench("one_master_pipelined_write",4);
      arch_bench("one_master_pipelined_read",5);
      arch_bench("two_masters_pipelined_write",6);
      arch_bench("two_masters_pipelined_read",7);
      arch_bench("two_masters_pipelined_mixed",8);
      // Deterministic head-of-line cases use the same 40-cycle hold in all profiles.
      arch_release_test(1); arch_release_test(0);
      $display("PASS architecture benchmark profile=%0d",ARCH_PROFILE); $finish;
    end
    if ($test$plusargs("ARCH_TEST")) begin
      stage="architecture sequential and error regression";
      for(int m=0;m<2;m++) for(int s=0;s<2;s++)
        for(int beats=1;beats<=2;beats++) for(int id=0;id<4;id++) begin
          write_tx(m,s,512+m*256+id*4,beats,id,id%2);
          read_tx(m,s,512+m*256+id*4,beats,id);
        end
      fork traffic(0); traffic(1); join
      stage="architecture concurrent traffic";
      fork arch_wstream(0,0,2,24); arch_rstream(0,1,2,24);
           arch_wstream(1,1,2,24); arch_rstream(1,0,2,24); join
      fork arch_wstream(0,0,1,24); arch_rstream(0,0,1,24);
           arch_wstream(1,0,1,24); arch_rstream(1,0,1,24); join
      fork arch_pipe_writer(0,0,8); arch_pipe_reader(0,0,8);
           arch_pipe_writer(1,0,8); arch_pipe_reader(1,0,8); join
      if (ARCH_SPLIT_RW && (arch_peak_live!=2 || arch_overlap_cycles==0))
        $fatal(1,"Independent read/write admission was not exercised");
      if (!ARCH_SPLIT_RW && arch_peak_live!=1) $fatal(1,"Shared capacity changed");
      for(int m=0;m<2;m++) for(int d=0;d<2;d++) begin
        for(int bad=0;bad<9;bad++) error_tx(m,d,bad);
        for(int len=0;len<16;len++) error_tx(m,d,100+len);
      end
      arch_release_test(1); arch_release_test(0); arch_capacity_test();
      if(addresses!=writes+reads) $fatal(1,"Architecture lost completed transaction");
      $display("ARCH_COUNTS addresses=%0d writes=%0d reads=%0d overlap=%0d peak=%0d",
        addresses,writes,reads,arch_overlap_cycles,arch_peak_live);
      reset_fabric(); send_aw(2); send_w(0); reset_fabric();
      send_ar(2); repeat(3) @(negedge clk); reset_fabric();
      if(ARCH_SPLIT_RW) begin
        @(negedge clk);
        driver_req[0].aw=address(0,3500,2,0); driver_req[0].awvalid=1;
        driver_req[0].ar=address(1,3500,2,2); driver_req[0].arvalid=1;
        repeat(8) @(negedge clk); reset_fabric();
      end
      write_tx(0,1,3500,2,2,1); read_tx(0,1,3500,2,2);
      $display("PASS architecture seed=%0d profile=%0d",seed,ARCH_PROFILE); $finish;
    end
