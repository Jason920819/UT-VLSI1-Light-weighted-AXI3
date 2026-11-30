`default_nettype none
module axi_write_path (
  input  logic                 clk,
  input  logic                 rst_n,
  input  axi3_pkg::m_req_t      m_req_i [0:1],
  output axi3_pkg::m_rsp_t      m_rsp_o [0:1],
  output axi3_pkg::s_req_t      s_req_o [0:1],
  input  axi3_pkg::s_rsp_t      s_rsp_i [0:1],
  input  logic [1:0]           aw_allow_i,
  output logic [1:0]           aw_accept_o,
  output logic [1:0]           write_done_o
);
  import axi3_pkg::*;
  // Separate address, W and B storage preserves channel independence. W uses a
  // two-entry FIFO per master so a burst can move one beat per clock.
  // Each master can own only one write transaction, enforced by has_q and tracker.
  m_a_t address_q [0:1];
  m_b_t b_q [0:1];
  logic [1:0] has_q, bfull_q, bbad_q, legal, data_enabled;
  logic [4:0] input_left_q [0:1];
  logic [1:0] select [0:1];
  logic [1:0] request [0:1];
  logic [1:0] release_slot, owner, owned;
  typedef enum logic [1:0] {ADDRESS, DATA, RESPONSE, DRAIN} phase_t;
  phase_t phase_q [0:1];
  logic [4:0] remaining_q [0:1];
  // W FIFO interface, per master.
  m_w_t w_head [0:1];
  logic [1:0] w_push, w_in_bad, w_ready, w_valid, w_head_bad, w_pop, error_pop;

  for (genvar m=0; m<2; m++) begin : g_decode
    axi_addr_decoder u_decoder (.addr_i(address_q[m].addr),
      .select_o(select[m]), .hit_o());
    // legal is registered at address capture (see always_ff), so the burst
    // legality check is evaluated once on the incoming address instead of
    // feeding every downstream control path from address_q.
    // WID/WLAST violations are classified on capture and held at the head.
    assign w_in_bad[m] = (m_req_i[m].w.id != address_q[m].id) ||
                         (m_req_i[m].w.last != (input_left_q[m] == 5'd1));
    axi_fifo2 #(.WIDTH($bits(m_w_t)), .RESET_DATA(FIFO_RESET_DATA)) u_w_buffer (
      .clk(clk), .rst_n(rst_n),
      .push_i(w_push[m]), .data_i(m_req_i[m].w), .bad_i(w_in_bad[m]), .ready_o(w_ready[m]),
      .pop_i(w_pop[m]), .valid_o(w_valid[m]), .data_o(w_head[m]), .bad_o(w_head_bad[m]));
  end
  for (genvar s=0; s<2; s++) begin : g_slave
    for (genvar m=0; m<2; m++) begin : g_request
      assign request[s][m] = has_q[m] && legal[m] && select[m][s];
    end
    axi_arbiter u_arbiter (.clk(clk), .rst_n(rst_n),
      .request_i(request[s]), .release_i(release_slot[s]),
      .grant_o(), .owner_o(owner[s]), .owner_valid_o(owned[s]));
  end

  always_comb begin
    // Legal W traffic waits for the downstream AW handshake. Rejected AW
    // traffic instead drains into the internal error responder.
    for (int m=0; m<2; m++) data_enabled[m] = has_q[m] && !legal[m];
    for (int s=0; s<2; s++)
      if (owned[s] && (phase_q[s] == DATA)) data_enabled[owner[s]] = 1'b1;
    for (int m=0; m<2; m++) begin
      m_rsp_o[m] = '0;
      m_rsp_o[m].awready = rst_n && aw_allow_i[m] && !has_q[m];
      // w_ready is the FIFO's registered full flag: no READY lookahead.
      m_rsp_o[m].wready = rst_n && data_enabled[m] && w_ready[m] && (input_left_q[m] != 0);
      m_rsp_o[m].b = rst_n ? b_q[m] : m_b_t'('0);
      m_rsp_o[m].bvalid = rst_n && bfull_q[m] && !bbad_q[m];
      aw_accept_o[m] = m_req_i[m].awvalid && m_rsp_o[m].awready;
      write_done_o[m] = m_rsp_o[m].bvalid && m_req_i[m].bready;
      w_push[m] = m_req_i[m].wvalid && m_rsp_o[m].wready;
      // A rejected AW must consume every declared W beat before returning
      // B. It never writes to a real slave, including for a 16-beat request.
      error_pop[m] = rst_n && has_q[m] && !legal[m] && w_valid[m] && !w_head_bad[m];
      w_pop[m] = error_pop[m];
    end
    release_slot = '0;
    for (int s=0; s<2; s++) begin
      s_req_o[s] = '0;
      if (rst_n && owned[s]) begin
        if (phase_q[s] == ADDRESS) begin
          s_req_o[s].aw = {owner[s],address_q[owner[s]]};
          s_req_o[s].awvalid = has_q[owner[s]];
        end
        if (phase_q[s] == DATA) begin
          s_req_o[s].w = {owner[s],w_head[owner[s]]};
          s_req_o[s].wvalid = w_valid[owner[s]] && !w_head_bad[owner[s]];
          // Legal owners never use the error drain, so pops do not collide.
          if (s_rsp_i[s].wready) w_pop[owner[s]] = s_req_o[s].wvalid;
        end
        s_req_o[s].bready = (phase_q[s] == RESPONSE) && !bfull_q[owner[s]];
        release_slot[s] = (phase_q[s] == DRAIN) && write_done_o[owner[s]];
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      has_q <= '0; legal <= '0; bfull_q <= '0; bbad_q <= '0;
      for (int m=0; m<2; m++) begin
        address_q[m] <= '0; b_q[m] <= '0; input_left_q[m] <= '0;
      end
      for (int s=0; s<2; s++) begin
        phase_q[s] <= ADDRESS; remaining_q[s] <= '0;
      end
    end else begin
      for (int m=0; m<2; m++) begin
        if (aw_accept_o[m]) begin
          address_q[m] <= m_req_i[m].aw;
          legal[m] <= address_supported(m_req_i[m].aw);
          has_q[m] <= 1'b1;
          input_left_q[m] <= {1'b0,m_req_i[m].aw.len} + 5'd1;
        end
        if (w_push[m]) begin
          input_left_q[m] <= input_left_q[m] - 5'd1;
`ifndef SYNTHESIS
          assert (m_req_i[m].w.id == address_q[m].id)
            else $error("AXI_PROTOCOL_WID: WID must match the accepted AWID");
          assert (m_req_i[m].w.last == (input_left_q[m] == 5'd1))
            else $error("AXI_PROTOCOL_WLAST: WLAST must match AWLEN");
`endif
        end
        if (write_done_o[m]) begin
          has_q[m] <= 1'b0;
          bfull_q[m] <= 1'b0;
        end
        if (error_pop[m] && w_head[m].last) begin
          b_q[m] <= {address_q[m].id,address_error(address_q[m])};
          bfull_q[m] <= 1'b1;
          bbad_q[m] <= 1'b0;
        end
      end
      for (int s=0; s<2; s++) begin
        if (owned[s]) case (phase_q[s])
          ADDRESS: if (s_req_o[s].awvalid && s_rsp_i[s].awready) begin
            remaining_q[s] <= {1'b0,address_q[owner[s]].len} + 5'd1;
            phase_q[s] <= DATA;
          end
          DATA: if (s_req_o[s].wvalid && s_rsp_i[s].wready) begin
            remaining_q[s] <= remaining_q[s] - 5'd1;
            if (remaining_q[s] == 5'd1) phase_q[s] <= RESPONSE;
          end
          RESPONSE: if (s_rsp_i[s].bvalid && s_req_o[s].bready) begin
            b_q[owner[s]] <= {s_rsp_i[s].b.id[MASTER_ID_WIDTH-1:0],s_rsp_i[s].b.resp};
            bfull_q[owner[s]] <= 1'b1;
            bbad_q[owner[s]] <= (s_rsp_i[s].b.id != {owner[s],address_q[owner[s]].id}) ||
                              (s_rsp_i[s].b.resp == 2'b01);
`ifndef SYNTHESIS
            assert (s_rsp_i[s].b.id == {owner[s],address_q[owner[s]].id})
              else $error("AXI_PROTOCOL_BID: slave returned the wrong transaction ID");
            assert (s_rsp_i[s].b.resp != 2'b01)
              else $error("AXI_PROTOCOL_BRESP: exclusive responses are outside baseline scope");
`endif
            phase_q[s] <= DRAIN;
          end
          // Releasing at the slave B handshake would allow premature reuse.
          DRAIN: if (release_slot[s]) phase_q[s] <= ADDRESS;
          default: phase_q[s] <= ADDRESS;
        endcase
      end
    end
  end
`ifndef SYNTHESIS
  // The registered legality must equal the combinational check it replaces.
  always_ff @(posedge clk) if (rst_n) for (int m=0; m<2; m++)
    if (has_q[m]) assert (legal[m] == address_supported(address_q[m]))
      else $error("LEGAL_Q_MISMATCH: registered legality differs for master %0d", m);
`endif
endmodule
`default_nettype wire
