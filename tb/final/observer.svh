  // Independent end-to-end accounting; reset cancellations remain explicit.
  bit final_mode;
  bit f_live[2][2], f_pending[2][2];
  int f_accept[2][2], f_offer[2][2], f_issue[2][2];
  int f_accepted, f_completed, f_aborted, f_read_beats, f_write_beats, f_useful_bytes;
  int f_last_down_b[2], f_last_down_r[2];
  int f_phase;
  bit f_stress;
  int f_schedule_epoch;
  int f_lane_accepted[2][2], f_lane_completed[2][2], f_lane_aborted[2][2];
  int f_cancelled_offers[2][2];

  // A pure cycle/seed/channel schedule avoids handshake-dependent RNG streams.
  // A forced opening every fourth cycle bounds each independent stall to three cycles.
  function automatic bit final_gate(input int s,ch,c);
    int unsigned x;
    x=32'(seed) ^ (32'(c-f_schedule_epoch)*32'h9e3779b9) ^ (32'(s+1)*32'h85ebca6b) ^ (32'(ch+1)*32'hc2b2ae35);
    x^=x<<13; x^=x>>17; x^=x<<5;
    return ((c-f_schedule_epoch+ch+s)%4==3) || (x%4!=0);
  endfunction

  // Independent transaction-keyed schedules do not consume shared RNG state.
  // Different handshakes therefore cannot change the next source's delay draw.
  function automatic int final_delay(input int m,s,ch,index,beat,maximum);
    int unsigned x;
    x=32'(seed) ^ (32'(m+1)*32'h9e3779b9) ^ (32'(s+1)*32'h85ebca6b) ^
      (32'(ch+1)*32'hc2b2ae35) ^ (32'(index)*32'h27d4eb2d) ^ 32'(beat);
    x^=x<<13; x^=x>>17; x^=x<<5;
    return int'(x % 32'(maximum+1));
  endfunction

  task automatic final_init;
    final_mode=$test$plusargs("FINAL_TEST") || $test$plusargs("FINAL_BENCH");
    f_accepted=0; f_completed=0; f_aborted=0;
    f_read_beats=0; f_write_beats=0; f_useful_bytes=0; f_phase=0; f_stress=0; f_schedule_epoch=0;
    for(int m=0;m<2;m++) for(int d=0;d<2;d++) begin
      f_live[m][d]=0; f_pending[m][d]=0;
      f_lane_accepted[m][d]=0; f_lane_completed[m][d]=0; f_lane_aborted[m][d]=0;
      f_cancelled_offers[m][d]=0;
    end
  endtask

  task automatic final_observe;
    bit av,ready,done;
    m_a_t a;
    if(final_mode) begin
      if(!rst_n) begin
        for(int m=0;m<2;m++) for(int d=0;d<2;d++) begin
          if(f_live[m][d]) begin
            f_aborted++;
            f_lane_aborted[m][d]++;
            $display("FINAL_ABORT,%0d,%0d,%0d",f_phase,m,d);
          end
          if(f_pending[m][d]) begin
            f_cancelled_offers[m][d]++;
            $display("FINAL_CANCELLED_OFFER,%0d,%0d,%0d",f_phase,m,d);
          end
          f_live[m][d]=0; f_pending[m][d]=0;
        end
      end else begin
        if(f_stress && cycle-f_schedule_epoch>0 && cycle-f_schedule_epoch<=64) begin
          logic [7:0] calendar;
          for(int s=0;s<2;s++) for(int ch=0;ch<4;ch++) calendar[s*4+ch]=final_gate(s,ch,cycle);
          $display("FINAL_SCHEDULE,%0d,%0d,%02h",f_phase,cycle-f_schedule_epoch,calendar);
        end
        for(int m=0;m<2;m++) begin
          for(int d=0;d<2;d++) begin
            av=d ? driver_req[m].arvalid : driver_req[m].awvalid;
            ready=d ? mp[m].arready : mp[m].awready;
            a=d ? driver_req[m].ar : driver_req[m].aw;
            done=d ? (mp[m].rvalid && driver_req[m].rready && mp[m].r.last) :
                     (mp[m].bvalid && driver_req[m].bready);
            if(av && !f_pending[m][d]) begin f_pending[m][d]=1; f_offer[m][d]=cycle; end
            if(av && ready) begin
              if(f_live[m][d] || (!ARCH_SPLIT_RW && f_live[m][1-d]))
                $fatal(1,"Final capacity exceeded m=%0d d=%0d",m,d);
              f_live[m][d]=1; f_accept[m][d]=cycle; f_issue[m][d]=f_offer[m][d]; f_pending[m][d]=0; f_accepted++;
              f_lane_accepted[m][d]++;
              $display("FINAL_ACCEPT,%0d,%0d,%0d,%0d,%0d,%08h,%0d",f_phase,cycle,m,d,a.id,a.addr,int'(a.len)+1);
            end
            if(done && av) $display("FINAL_EVENT,%s,%0d",d ? "r_complete_pending_ar":"b_complete_pending_aw",m);
            if(done) begin
              if(!f_live[m][d]) $fatal(1,"Duplicate or stale completion");
              f_live[m][d]=0; f_completed++;
              f_lane_completed[m][d]++;
              $display("FINAL_LAT,%0d,%0d,%0d,%0d,%0d",f_phase,m,d,cycle-f_issue[m][d],cycle-f_accept[m][d]);
            end
            if(f_stress && ((f_pending[m][d] && cycle-f_offer[m][d]>512) ||
                            (f_live[m][d] && cycle-f_accept[m][d]>512)))
              $fatal(1,"Bounded progress exceeded 512 cycles under bounded endpoint stalls");
          end
          if(mp[m].bvalid && !driver_req[m].bready) $display("FINAL_EVENT,stall_b,%0d",m);
          if(mp[m].rvalid && !driver_req[m].rready) $display("FINAL_EVENT,stall_r,%0d",m);
          if(driver_req[m].wvalid && mp[m].wready) begin
            f_write_beats++; f_useful_bytes+=$countones(driver_req[m].w.strb);
            $display("FINAL_W,%0d,%0d,%032h,%04h",f_phase,m,driver_req[m].w.data,driver_req[m].w.strb);
          end
          if(mp[m].rvalid && driver_req[m].rready) f_read_beats++;
          if(f_live[m][0] && f_live[m][1]) $display("FINAL_EVENT,split,%0d",m);
        end
        for(int s=0;s<2;s++) begin
          if(sq[s].awvalid && !sp[s].awready) $display("FINAL_EVENT,stall_aw,%0d",s);
          if(sq[s].wvalid && !sp[s].wready) $display("FINAL_EVENT,stall_w,%0d",s);
          if(sq[s].arvalid && !sp[s].arready) $display("FINAL_EVENT,stall_ar,%0d",s);
          if(sq[s].bready && sp[s].bvalid) f_last_down_b[s]=cycle;
          if(sq[s].rready && sp[s].rvalid && sp[s].r.last) f_last_down_r[s]=cycle;
          if(sq[s].bready && sp[s].bvalid &&
             ((mp[0].bvalid && driver_req[0].bready)||(mp[1].bvalid && driver_req[1].bready)))
            $display("FINAL_EVENT,b_capture_and_complete,%0d",s);
          if(sq[s].rready && sp[s].rvalid && sp[s].r.last &&
             ((mp[0].rvalid && driver_req[0].rready && mp[0].r.last)||
              (mp[1].rvalid && driver_req[1].rready && mp[1].r.last)))
            $display("FINAL_EVENT,r_capture_and_complete,%0d",s);
        end
      end
    end
  endtask

  // The common drivers must themselves obey AXI source stability while stalled.
  for(genvar fm=0;fm<2;fm++) begin : g_final_source_stability
    assert property (@(posedge clk) disable iff(!rst_n || !final_mode)
      driver_req[fm].awvalid && !mp[fm].awready |=> driver_req[fm].awvalid && $stable(driver_req[fm].aw));
    assert property (@(posedge clk) disable iff(!rst_n || !final_mode)
      driver_req[fm].arvalid && !mp[fm].arready |=> driver_req[fm].arvalid && $stable(driver_req[fm].ar));
    assert property (@(posedge clk) disable iff(!rst_n || !final_mode)
      driver_req[fm].wvalid && !mp[fm].wready |=> driver_req[fm].wvalid && $stable(driver_req[fm].w));
  end
