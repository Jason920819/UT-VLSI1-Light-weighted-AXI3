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
  // One address slot and one R beat register per physical master. No output
  // handshake signal depends on an unregistered endpoint payload or READY.
  m_a_t address_q [0:1];
  m_r_t r_q [0:1];
  logic [1:0] has_q, rfull_q, rbad_q, legal;
  logic [4:0] error_left_q [0:1];
  logic [1:0] select [0:1];
  logic [1:0] request [0:1];
  logic [1:0] release_slot, owner, owned;
  logic [1:0] issued_q; // Address already forwarded; never arbitrate it twice.
  typedef enum logic [1:0] {ADDRESS, DATA, DRAIN} phase_t;
  phase_t phase_q [0:1];
  logic [4:0] remaining_q [0:1];

  for (genvar m=0; m<2; m++) begin : g_decode
    axi_addr_decoder u_decoder (.addr_i(address_q[m].addr),
      .select_o(select[m]), .hit_o());
    assign legal[m] = address_supported(address_q[m]);
  end
  for (genvar s=0; s<2; s++) begin : g_slave
    for (genvar m=0; m<2; m++) begin : g_request
      // A captured address cannot change target until its final response.
      assign request[s][m] = has_q[m] && legal[m] && select[m][s] &&
                              (!ARCH_EARLY_RELEASE || !issued_q[m]);
    end
    axi_arbiter #(.FAST_HANDOFF(ARCH_FAST_HANDOFF)) u_arbiter (.clk(clk), .rst_n(rst_n),
      .request_i(request[s]), .release_i(release_slot[s]),
      .grant_o(), .owner_o(owner[s]), .owner_valid_o(owned[s]));
  end

  always_comb begin
    for (int m=0; m<2; m++) begin
      m_rsp_o[m] = '0;
      // The shared reservation is registered. has_q blocks a second address
      // even when the master holds a next ARVALID throughout this transaction.
      m_rsp_o[m].arready = rst_n && ar_allow_i[m] && !has_q[m];
      m_rsp_o[m].r = rst_n ? r_q[m] : m_r_t'('0);
      m_rsp_o[m].rvalid = rst_n && rfull_q[m] && !rbad_q[m];
      ar_accept_o[m] = m_req_i[m].arvalid && m_rsp_o[m].arready;
      read_done_o[m] = m_rsp_o[m].rvalid && m_req_i[m].rready && r_q[m].last;
    end
    release_slot = '0;
    for (int s=0; s<2; s++) begin
      s_req_o[s] = '0;
      if (rst_n && owned[s]) begin
        if (phase_q[s] == ADDRESS) begin
          s_req_o[s].ar = {owner[s],address_q[owner[s]]};
          s_req_o[s].arvalid = has_q[owner[s]];
        end
        // Conservative one-entry buffer: full beats must leave before refill.
        // There is deliberately no combinational master-RREADY lookahead.
        s_req_o[s].rready = (phase_q[s] == DATA) && !rfull_q[owner[s]];
        release_slot[s] = ARCH_EARLY_RELEASE ?
          ((phase_q[s] == DATA) && s_rsp_i[s].rvalid && s_req_o[s].rready && (remaining_q[s] == 5'd1)) :
          ((phase_q[s] == DRAIN) && read_done_o[owner[s]]);
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      issued_q <= '0;
      has_q <= '0; rfull_q <= '0; rbad_q <= '0;
      for (int m=0; m<2; m++) begin
        address_q[m] <= '0; r_q[m] <= '0; error_left_q[m] <= '0;
      end
      for (int s=0; s<2; s++) begin
        phase_q[s] <= ADDRESS; remaining_q[s] <= '0;
      end
    end else begin
      for (int m=0; m<2; m++) begin
        if (ar_accept_o[m]) begin
          issued_q[m] <= 1'b0;
          address_q[m] <= m_req_i[m].ar;
          has_q[m] <= 1'b1;
          error_left_q[m] <= {1'b0,m_req_i[m].ar.len} + 5'd1;
        end
        if (m_rsp_o[m].rvalid && m_req_i[m].rready) rfull_q[m] <= 1'b0;
        if (read_done_o[m]) has_q[m] <= 1'b0;
        // Distributed default error responder: complete the declared number
        // of beats (up to 16 for rejected AXI3 lengths), always with zero data.
        if (has_q[m] && !legal[m] && !rfull_q[m] && (error_left_q[m] != 0)) begin
          r_q[m] <= {address_q[m].id,128'd0,address_error(address_q[m]),
                     (error_left_q[m] == 5'd1)};
          rfull_q[m] <= 1'b1;
          rbad_q[m] <= 1'b0;
          error_left_q[m] <= error_left_q[m] - 5'd1;
        end
      end
      for (int s=0; s<2; s++) begin
        if (owned[s]) case (phase_q[s])
          ADDRESS: if (s_req_o[s].arvalid && s_rsp_i[s].arready) begin
            if (ARCH_EARLY_RELEASE) issued_q[owner[s]] <= 1'b1;
            remaining_q[s] <= {1'b0,address_q[owner[s]].len} + 5'd1;
            phase_q[s] <= DATA;
          end
          DATA: if (s_rsp_i[s].rvalid && s_req_o[s].rready) begin
            r_q[owner[s]] <= {s_rsp_i[s].r.id[MASTER_ID_WIDTH-1:0],
                             s_rsp_i[s].r.data,s_rsp_i[s].r.resp,s_rsp_i[s].r.last};
            rfull_q[owner[s]] <= 1'b1;
            // Detect violations when captured, not by feeding raw ID/LAST
            // back into READY. A bad captured beat is held until reset.
            rbad_q[owner[s]] <= (s_rsp_i[s].r.id != {owner[s],address_q[owner[s]].id}) ||
              (s_rsp_i[s].r.last != (remaining_q[s] == 5'd1)) || (s_rsp_i[s].r.resp == 2'b01);
`ifndef SYNTHESIS
            assert (s_rsp_i[s].r.id == {owner[s],address_q[owner[s]].id})
              else $error("AXI_PROTOCOL_RID: slave returned the wrong transaction ID");
            assert (s_rsp_i[s].r.last == (remaining_q[s] == 5'd1))
              else $error("AXI_PROTOCOL_RLAST: slave returned an incorrect final-beat flag");
            assert (s_rsp_i[s].r.resp != 2'b01)
              else $error("AXI_PROTOCOL_RRESP: exclusive responses are outside baseline scope");
`endif
            remaining_q[s] <= remaining_q[s] - 5'd1;
            if (remaining_q[s] == 5'd1)
              phase_q[s] <= ARCH_EARLY_RELEASE ? ADDRESS : DRAIN;
          end
          // Reference mode keeps ownership until the buffered final R is consumed.
          DRAIN: if (release_slot[s]) phase_q[s] <= ADDRESS;
          default: phase_q[s] <= ADDRESS;
        endcase
      end
    end
  end
endmodule
`default_nettype wire
