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
  // Separate address, W and B registers preserve channel independence. Each
  // master can own only one write transaction, enforced by has_q and tracker.
  m_a_t address_q [0:1];
  m_w_t w_q [0:1];
  m_b_t b_q [0:1];
  logic [1:0] has_q, wfull_q, wbad_q, bfull_q, bbad_q, legal, data_enabled;
  logic [4:0] input_left_q [0:1];
  logic [1:0] select [0:1];
  logic [1:0] request [0:1];
  logic [1:0] release_slot, owner, owned;
  logic [1:0] issued_q; // Address already forwarded; never arbitrate it twice.
  typedef enum logic [1:0] {ADDRESS, DATA, RESPONSE, DRAIN} phase_t;
  phase_t phase_q [0:1];
  logic [4:0] remaining_q [0:1];

  for (genvar m=0; m<2; m++) begin : g_decode
    axi_addr_decoder u_decoder (.addr_i(address_q[m].addr),
      .select_o(select[m]), .hit_o());
    assign legal[m] = address_supported(address_q[m]);
  end
  for (genvar s=0; s<2; s++) begin : g_slave
    for (genvar m=0; m<2; m++) begin : g_request
      assign request[s][m] = has_q[m] && legal[m] && select[m][s] &&
                              (!ARCH_EARLY_RELEASE || !issued_q[m]);
    end
    axi_arbiter #(.FAST_HANDOFF(ARCH_FAST_HANDOFF)) u_arbiter (.clk(clk), .rst_n(rst_n),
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
      m_rsp_o[m].wready = rst_n && data_enabled[m] && !wfull_q[m] && (input_left_q[m] != 0);
      m_rsp_o[m].b = rst_n ? b_q[m] : m_b_t'('0);
      m_rsp_o[m].bvalid = rst_n && bfull_q[m] && !bbad_q[m];
      aw_accept_o[m] = m_req_i[m].awvalid && m_rsp_o[m].awready;
      write_done_o[m] = m_rsp_o[m].bvalid && m_req_i[m].bready;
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
          s_req_o[s].w = {owner[s],w_q[owner[s]]};
          s_req_o[s].wvalid = wfull_q[owner[s]] && !wbad_q[owner[s]];
        end
        s_req_o[s].bready = (phase_q[s] == RESPONSE) && !bfull_q[owner[s]];
        release_slot[s] = ARCH_EARLY_RELEASE ?
          ((phase_q[s] == RESPONSE) && s_rsp_i[s].bvalid && s_req_o[s].bready) :
          ((phase_q[s] == DRAIN) && write_done_o[owner[s]]);
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      issued_q <= '0;
      has_q <= '0; wfull_q <= '0; wbad_q <= '0; bfull_q <= '0; bbad_q <= '0;
      for (int m=0; m<2; m++) begin
        address_q[m] <= '0; w_q[m] <= '0; b_q[m] <= '0; input_left_q[m] <= '0;
      end
      for (int s=0; s<2; s++) begin
        phase_q[s] <= ADDRESS; remaining_q[s] <= '0;
      end
    end else begin
      for (int m=0; m<2; m++) begin
        if (aw_accept_o[m]) begin
          issued_q[m] <= 1'b0;
          address_q[m] <= m_req_i[m].aw;
          has_q[m] <= 1'b1;
          input_left_q[m] <= {1'b0,m_req_i[m].aw.len} + 5'd1;
        end
        if (m_req_i[m].wvalid && m_rsp_o[m].wready) begin
          w_q[m] <= m_req_i[m].w;
          wfull_q[m] <= 1'b1;
          wbad_q[m] <= (m_req_i[m].w.id != address_q[m].id) ||
                       (m_req_i[m].w.last != (input_left_q[m] == 5'd1));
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
        // A rejected AW must consume every declared W beat before returning
        // B. It never writes to a real slave, including for a 16-beat request.
        if (has_q[m] && !legal[m] && wfull_q[m] && !wbad_q[m]) begin
          wfull_q[m] <= 1'b0;
          if (w_q[m].last) begin
            b_q[m] <= {address_q[m].id,address_error(address_q[m])};
            bfull_q[m] <= 1'b1;
            bbad_q[m] <= 1'b0;
          end
        end
      end
      for (int s=0; s<2; s++) begin
        if (owned[s]) case (phase_q[s])
          ADDRESS: if (s_req_o[s].awvalid && s_rsp_i[s].awready) begin
            if (ARCH_EARLY_RELEASE) issued_q[owner[s]] <= 1'b1;
            remaining_q[s] <= {1'b0,address_q[owner[s]].len} + 5'd1;
            phase_q[s] <= DATA;
          end
          DATA: if (s_req_o[s].wvalid && s_rsp_i[s].wready) begin
            wfull_q[owner[s]] <= 1'b0;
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
            phase_q[s] <= ARCH_EARLY_RELEASE ? ADDRESS : DRAIN;
          end
          // Early mode retains the master response and blocks its issued address.
          DRAIN: if (release_slot[s]) phase_q[s] <= ADDRESS;
          default: phase_q[s] <= ADDRESS;
        endcase
      end
    end
  end
endmodule
`default_nettype wire
