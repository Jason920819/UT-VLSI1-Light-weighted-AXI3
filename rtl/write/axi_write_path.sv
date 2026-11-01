// Interface skeleton only: no transaction processing is implemented.
// Constant outputs deliberately prevent handshakes; see docs/interfaces.md.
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
  // Owns AW/W/B only; all other bundle fields MUST stay zero.
  // TODO: qualify SIZE_FULL, 16-byte alignment and whole-burst bounds.
  // DATA_WIDTH=128 and WSTRB=16 through the shared package types.
  // TODO: retained owner metadata, beat tracking and round-robin routing.
  logic [1:0] decode_select [0:1];
  logic [1:0] decode_hit;
  logic [1:0] arb_request [0:1];
  logic [1:0] arb_release;
  logic [1:0] arb_grant [0:1];
  logic [1:0] arb_owner;
  logic [1:0] arb_owner_valid;
  for (genvar m = 0; m < 2; m++) begin : g_decode
    axi_addr_decoder u_decoder (
      .addr_i(m_req_i[m].aw.addr),
      .select_o(decode_select[m]), .hit_o(decode_hit[m])
    );
  end
  for (genvar s = 0; s < 2; s++) begin : g_slave
    axi_arbiter u_arbiter (
      .clk(clk), .rst_n(rst_n), .request_i(arb_request[s]),
      .release_i(arb_release[s]), .grant_o(arb_grant[s]),
      .owner_o(arb_owner[s]), .owner_valid_o(arb_owner_valid[s])
    );
    // TODO: request[m] = VALID & allow[m] & legal & decode_select[m][s].
    // release uses the owning master's final response handshake.
    assign arb_request[s] = '0;
    assign s_req_o[s] = '0;
  end
  assign arb_release = '0;
  for (genvar m = 0; m < 2; m++) begin : g_inert
    assign m_rsp_o[m] = '0;
  end
  assign aw_accept_o = '0;
  assign write_done_o = '0;
endmodule
`default_nettype wire
