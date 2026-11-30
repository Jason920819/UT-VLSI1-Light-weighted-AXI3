`default_nettype none
module axi_read_path (
  input  logic                 clk,
  input  logic                 rst_n,
  input  axi3_pkg::m_req_t      m_req_i [0:1],
  output axi3_pkg::m_rsp_t      m_rsp_o [0:1],
  output axi3_pkg::s_req_t      s_req_o [0:1],
  input  axi3_pkg::s_rsp_t      s_rsp_i [0:1],
  input  logic [1:0]           ar_allow_i,
  output logic [1:0]           ar_accept_o,
  output logic [1:0]           read_done_o
);
  import axi3_pkg::*;
  // One address slot and one two-entry R FIFO per physical master. No
  // output handshake signal depends on an unregistered endpoint payload or READY.
  m_a_t address_q [0:1];
  logic [1:0] has_q, legal;
  logic [4:0] error_left_q [0:1];
  logic [1:0] select [0:1];
  logic [1:0] request [0:1];
  logic [1:0] release_slot, owner, owned;
  typedef enum logic [1:0] {ADDRESS, DATA, DRAIN} phase_t;
  phase_t phase_q [0:1];
  logic [4:0] remaining_q [0:1];
  // R FIFO interface, per master.
  m_r_t r_in [0:1], r_head [0:1];
  logic [1:0] r_push, r_in_bad, r_ready, r_valid, r_head_bad, r_pop, error_push;

  for (genvar m=0; m<2; m++) begin : g_decode
    axi_addr_decoder u_decoder (.addr_i(address_q[m].addr),
      .select_o(select[m]), .hit_o());
    // legal is registered at address capture (see always_ff), so the burst
    // legality check is evaluated once on the incoming address instead of
    // feeding every downstream control path from address_q.
    axi_fifo2 #(.WIDTH($bits(m_r_t)), .RESET_DATA(FIFO_RESET_DATA)) u_r_buffer (
      .clk(clk), .rst_n(rst_n),
      .push_i(r_push[m]), .data_i(r_in[m]), .bad_i(r_in_bad[m]), .ready_o(r_ready[m]),
      .pop_i(r_pop[m]), .valid_o(r_valid[m]), .data_o(r_head[m]), .bad_o(r_head_bad[m]));
  end
  for (genvar s=0; s<2; s++) begin : g_slave
    for (genvar m=0; m<2; m++) begin : g_request
      // A captured address cannot change target until its final response.
      assign request[s][m] = has_q[m] && legal[m] && select[m][s];
    end
    axi_arbiter u_arbiter (.clk(clk), .rst_n(rst_n),
      .request_i(request[s]), .release_i(release_slot[s]),
      .grant_o(), .owner_o(owner[s]), .owner_valid_o(owned[s]));
  end

  always_comb begin
    for (int m=0; m<2; m++) begin
      m_rsp_o[m] = '0;
      // The shared reservation is registered. has_q blocks a second address
      // even when the master holds a next ARVALID throughout this transaction.
      m_rsp_o[m].arready = rst_n && ar_allow_i[m] && !has_q[m];
      m_rsp_o[m].r = rst_n ? r_head[m] : m_r_t'('0);
      m_rsp_o[m].rvalid = rst_n && r_valid[m] && !r_head_bad[m];
      ar_accept_o[m] = m_req_i[m].arvalid && m_rsp_o[m].arready;
      r_pop[m] = m_rsp_o[m].rvalid && m_req_i[m].rready;
      read_done_o[m] = r_pop[m] && r_head[m].last;
      // Distributed default error responder: complete the declared number of
      // beats (up to 16 for rejected AXI3 lengths), always with zero data.
      error_push[m] = rst_n && has_q[m] && !legal[m] && r_ready[m] && (error_left_q[m] != 0);
      r_push[m] = error_push[m];
      r_in[m] = {address_q[m].id,128'd0,address_error(address_q[m]),(error_left_q[m] == 5'd1)};
      r_in_bad[m] = 1'b0;
    end
    release_slot = '0;
    for (int s=0; s<2; s++) begin
      s_req_o[s] = '0;
      if (rst_n && owned[s]) begin
        if (phase_q[s] == ADDRESS) begin
          s_req_o[s].ar = {owner[s],address_q[owner[s]]};
          s_req_o[s].arvalid = has_q[owner[s]];
        end
        // READY comes from the FIFO's registered full flag, so there is no
        // combinational master-RREADY lookahead, yet a beat can enter every
        // cycle while the master keeps up.
        s_req_o[s].rready = (phase_q[s] == DATA) && r_ready[owner[s]];
        release_slot[s] = (phase_q[s] == DRAIN) && read_done_o[owner[s]];
        if ((phase_q[s] == DATA) && s_rsp_i[s].rvalid && s_req_o[s].rready) begin
          // Legal owners never use the error responder, so pushes do not collide.
          r_push[owner[s]] = 1'b1;
          r_in[owner[s]] = {s_rsp_i[s].r.id[MASTER_ID_WIDTH-1:0],
                            s_rsp_i[s].r.data,s_rsp_i[s].r.resp,s_rsp_i[s].r.last};
          // Detect violations when captured, not by feeding raw ID/LAST
          // back into READY. A bad captured beat is held until reset.
          r_in_bad[owner[s]] = (s_rsp_i[s].r.id != {owner[s],address_q[owner[s]].id}) ||
            (s_rsp_i[s].r.last != (remaining_q[s] == 5'd1)) || (s_rsp_i[s].r.resp == 2'b01);
        end
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      has_q <= '0; legal <= '0;
      for (int m=0; m<2; m++) begin
        address_q[m] <= '0; error_left_q[m] <= '0;
      end
      for (int s=0; s<2; s++) begin
        phase_q[s] <= ADDRESS; remaining_q[s] <= '0;
      end
    end else begin
      for (int m=0; m<2; m++) begin
        if (ar_accept_o[m]) begin
          address_q[m] <= m_req_i[m].ar;
          legal[m] <= address_supported(m_req_i[m].ar);
          has_q[m] <= 1'b1;
          error_left_q[m] <= {1'b0,m_req_i[m].ar.len} + 5'd1;
        end
        if (read_done_o[m]) has_q[m] <= 1'b0;
        if (error_push[m]) error_left_q[m] <= error_left_q[m] - 5'd1;
      end
      for (int s=0; s<2; s++) begin
        if (owned[s]) case (phase_q[s])
          ADDRESS: if (s_req_o[s].arvalid && s_rsp_i[s].arready) begin
            remaining_q[s] <= {1'b0,address_q[owner[s]].len} + 5'd1;
            phase_q[s] <= DATA;
          end
          DATA: if (s_rsp_i[s].rvalid && s_req_o[s].rready) begin
`ifndef SYNTHESIS
            assert (s_rsp_i[s].r.id == {owner[s],address_q[owner[s]].id})
              else $error("AXI_PROTOCOL_RID: slave returned the wrong transaction ID");
            assert (s_rsp_i[s].r.last == (remaining_q[s] == 5'd1))
              else $error("AXI_PROTOCOL_RLAST: slave returned an incorrect final-beat flag");
            assert (s_rsp_i[s].r.resp != 2'b01)
              else $error("AXI_PROTOCOL_RRESP: exclusive responses are outside baseline scope");
`endif
            remaining_q[s] <= remaining_q[s] - 5'd1;
            if (remaining_q[s] == 5'd1) phase_q[s] <= DRAIN;
          end
          // Keep the owner while the final R is buffered or stalled upstream.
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
