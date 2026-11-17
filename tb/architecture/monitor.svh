  // Independent read/write accounting for the architectural workload. The
  // frozen baseline monitor remains unchanged in tb_axi_interconnect.sv.
  bit arch_read_live [0:1], arch_write_live [0:1];
  int arch_rcycle [0:1], arch_wcycle [0:1];
  bit arch_aw_pending [0:1], arch_ar_pending [0:1];
  int arch_aw_offer [0:1], arch_ar_offer [0:1];
  int arch_wissue [0:1], arch_rissue [0:1];
  int arch_read_e2e_sum, arch_write_e2e_sum;
  int arch_overlap_cycles, arch_peak_live;
  always @(posedge clk) begin
    cycle <= cycle+1;
    if (cycle > 60000) $fatal(1,"Architecture watchdog timeout stage=%s",stage);
    for (int m=0;m<2;m++) begin
      if (!rst_n) begin
        arch_read_live[m]=0; arch_write_live[m]=0;
        arch_aw_pending[m]=0; arch_ar_pending[m]=0;
        read_left[m]=0; write_left[m]=0;
      end else begin
        // Observe the first clock edge on which each pending VALID is visible.
        // This includes admission waiting, which accepted-address latency omits.
        if(driver_req[m].awvalid && !arch_aw_pending[m]) begin
          arch_aw_pending[m]=1; arch_aw_offer[m]=cycle;
        end
        if(driver_req[m].arvalid && !arch_ar_pending[m]) begin
          arch_ar_pending[m]=1; arch_ar_offer[m]=cycle;
        end
        if (driver_req[m].awvalid && mp[m].awready) begin
          if (arch_write_live[m] || (!ARCH_SPLIT_RW && arch_read_live[m]))
            $fatal(1,"Write admission capacity exceeded");
          arch_write_live[m]=1; accepted_aw[m]=driver_req[m].aw;
          write_left[m]=int'(driver_req[m].aw.len)+1;
          arch_wcycle[m]=cycle; addresses++;
          arch_wissue[m]=arch_aw_offer[m]; arch_aw_pending[m]=0;
        end
        if (driver_req[m].arvalid && mp[m].arready) begin
          if (arch_read_live[m] || (!ARCH_SPLIT_RW && arch_write_live[m]))
            $fatal(1,"Read admission capacity exceeded");
          arch_read_live[m]=1; accepted_ar[m]=driver_req[m].ar;
          read_left[m]=int'(driver_req[m].ar.len)+1;
          arch_rcycle[m]=cycle; addresses++;
          arch_rissue[m]=arch_ar_offer[m]; arch_ar_pending[m]=0;
        end
        if (arch_read_live[m] && arch_write_live[m]) arch_overlap_cycles++;
        if (int'(arch_read_live[m])+int'(arch_write_live[m]) > arch_peak_live)
          arch_peak_live=int'(arch_read_live[m])+int'(arch_write_live[m]);
        if (driver_req[m].wvalid && mp[m].wready) begin
          if (!arch_write_live[m] || write_left[m]<=0 || driver_req[m].w.id!=accepted_aw[m].id ||
              driver_req[m].w.last!=(write_left[m]==1)) $fatal(1,"W accounting mismatch");
          write_left[m]--; beats_total++;
        end
        if (mp[m].bvalid && driver_req[m].bready) begin
          if (!arch_write_live[m] || write_left[m]!=0 || mp[m].b.id!=accepted_aw[m].id)
            $fatal(1,"B accounting mismatch");
          arch_write_live[m]=0; writes++;
          write_latency_sum+=cycle-arch_wcycle[m];
          arch_write_e2e_sum+=cycle-arch_wissue[m];
        end
        if (mp[m].rvalid && driver_req[m].rready) begin
          if (!arch_read_live[m] || read_left[m]<=0 || mp[m].r.id!=accepted_ar[m].id ||
              mp[m].r.last!=(read_left[m]==1)) $fatal(1,"R accounting mismatch");
          read_left[m]--; beats_total++;
          if (mp[m].r.last) begin
            arch_read_live[m]=0; reads++;
            read_latency_sum+=cycle-arch_rcycle[m];
            arch_read_e2e_sum+=cycle-arch_rissue[m];
          end
        end
      end
    end
    if (rst_n) for (int s=0;s<2;s++) begin
      if (sq[s].awvalid && !sp[s].awready) stall_aw++;
      if (sq[s].wvalid && !sp[s].wready) stall_w++;
      if (mp[s].bvalid && !driver_req[s].bready) stall_b++;
      if (sq[s].arvalid && !sp[s].arready) stall_ar++;
      if (mp[s].rvalid && !driver_req[s].rready) stall_r++;
      if (sq[s].awvalid && sp[s].awready) begin
        if (!arch_write_live[sq[s].aw.id[2]] ||
            sq[s].aw!={sq[s].aw.id[2],accepted_aw[sq[s].aw.id[2]]})
          $fatal(1,"Buffered AW mismatch");
        write_forwarded_m[sq[s].aw.id[2]]++;
      end
      if (sq[s].arvalid && sp[s].arready) begin
        if (!arch_read_live[sq[s].ar.id[2]] ||
            sq[s].ar!={sq[s].ar.id[2],accepted_ar[sq[s].ar.id[2]]})
          $fatal(1,"Buffered AR mismatch");
        read_forwarded_m[sq[s].ar.id[2]]++;
      end
    end
  end
