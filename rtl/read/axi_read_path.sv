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
  logic [1:0] select [0:1];
  logic [1:0] hit, legal;
  logic [1:0] request [0:1];
  logic [1:0] release_slot, owner, owned;
  logic [1:0] master_owned;
  logic [1:0] grant [0:1];
  // Each slave has its own phase, saved ID and remaining-beat counter.
  typedef enum logic [1:0] {ADDRESS, DATA, RESPONSE} phase_t;
  phase_t phase_q [0:1];
  logic [MASTER_ID_WIDTH-1:0] id_q [0:1];
  logic [1:0] remaining_q [0:1];

  for (genvar m=0; m<2; m++) begin : g_decode
    // Allow stays high while active. Block a pending next AR from acquiring
    // the other slave before this master's current slot has been released.
    assign master_owned[m] = (owned[0] && (owner[0] == 1'(m))) ||
                             (owned[1] && (owner[1] == 1'(m)));
    axi_addr_decoder u_decoder (.addr_i(m_req_i[m].ar.addr),
      .select_o(select[m]), .hit_o(hit[m]));
    // With aligned 16-byte beats, only a two-beat start at 0xFF0 crosses 4 KiB.
    // The 64 KiB windows are page aligned, so this also prevents window crossing.
    assign legal[m] = hit[m] && (m_req_i[m].ar.len <= 4'd1) &&
      (m_req_i[m].ar.size == SIZE_FULL) &&
      (m_req_i[m].ar.burst == BURST_INCR) &&
      (m_req_i[m].ar.addr[3:0] == 4'b0) &&
      !((m_req_i[m].ar.len == 4'd1) &&
        (m_req_i[m].ar.addr[11:0] == 12'hff0));
  end
  for (genvar s=0; s<2; s++) begin : g_slave
    for (genvar m=0; m<2; m++) begin : g_request
      assign request[s][m] = rst_n && ar_allow_i[m] && !master_owned[m] &&
        m_req_i[m].arvalid && legal[m] && select[m][s];
    end
    axi_arbiter u_arbiter (.clk(clk), .rst_n(rst_n),
      .request_i(request[s]), .release_i(release_slot[s]),
      .grant_o(grant[s]), .owner_o(owner[s]), .owner_valid_o(owned[s]));
    always_ff @(posedge clk) begin
      if (!rst_n) begin
        phase_q[s] <= ADDRESS;
        id_q[s] <= '0;
        remaining_q[s] <= '0;
      end else if (owned[s]) begin
        case (phase_q[s])
          ADDRESS: if (s_req_o[s].arvalid && s_rsp_i[s].arready) begin
            // Address acceptance is simultaneous at both boundaries; no queue.
            id_q[s] <= m_req_i[owner[s]].ar.id;
            remaining_q[s] <= {1'b0, m_req_i[owner[s]].ar.len[0]} + 2'd1;
            phase_q[s] <= DATA;
          end
          DATA: if (s_rsp_i[s].rvalid && s_req_o[s].rready) begin
            remaining_q[s] <= remaining_q[s] - 2'd1;
            if (remaining_q[s] == 2'd1) phase_q[s] <= ADDRESS;
          end
          RESPONSE: if (release_slot[s]) phase_q[s] <= ADDRESS;
          default: phase_q[s] <= ADDRESS;
        endcase
      end
    end
  end

  always_comb begin
    // Set every unowned channel to zero so the top can combine paths safely.
    for (int m=0; m<2; m++) m_rsp_o[m] = '0;
    for (int s=0; s<2; s++) s_req_o[s] = '0;
    ar_accept_o = '0;
    read_done_o = '0;
    release_slot = '0;
    for (int s=0; s<2; s++) begin
      if (rst_n && owned[s]) begin
        if (phase_q[s] == ADDRESS) begin
          // The source must hold its address until READY. Ownership and allow
          // remain sticky, so a READY stall cannot retract or change this offer.
          s_req_o[s].ar = {owner[s], m_req_i[owner[s]].ar};
          s_req_o[s].arvalid = m_req_i[owner[s]].arvalid;
          m_rsp_o[owner[s]].arready = s_rsp_i[s].arready;
          ar_accept_o[owner[s]] = s_req_o[s].arvalid && s_rsp_i[s].arready;
        end
        if ((phase_q[s] == DATA) &&
            (s_rsp_i[s].r.id == {owner[s], id_q[s]}) &&
            (s_rsp_i[s].r.last == (remaining_q[s] == 2'd1))) begin
          // A stalled R beat stays with its owner and does not decrement count.
          m_rsp_o[owner[s]].r = {s_rsp_i[s].r.id[MASTER_ID_WIDTH-1:0],
            s_rsp_i[s].r.data, s_rsp_i[s].r.resp, s_rsp_i[s].r.last};
          m_rsp_o[owner[s]].rvalid = s_rsp_i[s].rvalid;
          s_req_o[s].rready = m_req_i[owner[s]].rready;
          release_slot[s] = s_rsp_i[s].rvalid && s_req_o[s].rready &&
                            (remaining_q[s] == 2'd1);
          read_done_o[owner[s]] = release_slot[s];
        end
      end
    end
  end

endmodule
`default_nettype wire
