// Functional restricted AXI3 fabric; see docs/read_write_design_and_integration.md.
`default_nettype none
module axi_interconnect_top (
  input  logic            clk,
  input  logic            rst_n,
  input  axi3_pkg::m_req_t m_req_i [0:1], // Index is the physical master.
  output axi3_pkg::m_rsp_t m_rsp_o [0:1],
  output axi3_pkg::s_req_t s_req_o [0:1], // Index is the physical slave.
  input  axi3_pkg::s_rsp_t s_rsp_i [0:1]
);
  axi3_pkg::m_rsp_t read_m_rsp [0:1], write_m_rsp [0:1];
  axi3_pkg::s_req_t read_s_req [0:1], write_s_req [0:1];
  logic [1:0] aw_request, ar_request, aw_allow, ar_allow;
  logic [1:0] aw_accept, ar_accept, write_done, read_done, busy;

  axi_master_tracker #(.FAST_HANDOFF(axi3_pkg::ARCH_FAST_HANDOFF),
                       .SPLIT_RW(axi3_pkg::ARCH_SPLIT_RW)) u_tracker (
    .clk(clk), .rst_n(rst_n), .aw_request_i(aw_request),
    .ar_request_i(ar_request), .aw_accept_i(aw_accept),
    .ar_accept_i(ar_accept), .write_done_i(write_done),
    .read_done_i(read_done), .aw_allow_o(aw_allow),
    .ar_allow_o(ar_allow), .busy_o(busy)
  );
  axi_read_path u_read (
    .clk(clk), .rst_n(rst_n), .m_req_i(m_req_i), .m_rsp_o(read_m_rsp),
    .s_req_o(read_s_req), .s_rsp_i(s_rsp_i), .ar_allow_i(ar_allow),
    .ar_accept_o(ar_accept), .read_done_o(read_done)
  );
  axi_write_path u_write (
    .clk(clk), .rst_n(rst_n), .m_req_i(m_req_i), .m_rsp_o(write_m_rsp),
    .s_req_o(write_s_req), .s_rsp_i(s_rsp_i), .aw_allow_i(aw_allow),
    .aw_accept_o(aw_accept), .write_done_o(write_done)
  );
  // Explicit channel ownership avoids OR-merging independently driven fields.
  for (genvar m = 0; m < 2; m++) begin : g_master
    assign aw_request[m] = m_req_i[m].awvalid;
    assign ar_request[m] = m_req_i[m].arvalid;
    assign m_rsp_o[m].awready = write_m_rsp[m].awready;
    assign m_rsp_o[m].wready = write_m_rsp[m].wready;
    assign m_rsp_o[m].b = write_m_rsp[m].b;
    assign m_rsp_o[m].bvalid = write_m_rsp[m].bvalid;
    assign m_rsp_o[m].arready = read_m_rsp[m].arready;
    assign m_rsp_o[m].r = read_m_rsp[m].r;
    assign m_rsp_o[m].rvalid = read_m_rsp[m].rvalid;
  end
  for (genvar s = 0; s < 2; s++) begin : g_slave
    assign s_req_o[s].aw = write_s_req[s].aw;
    assign s_req_o[s].awvalid = write_s_req[s].awvalid;
    assign s_req_o[s].w = write_s_req[s].w;
    assign s_req_o[s].wvalid = write_s_req[s].wvalid;
    assign s_req_o[s].bready = write_s_req[s].bready;
    assign s_req_o[s].ar = read_s_req[s].ar;
    assign s_req_o[s].arvalid = read_s_req[s].arvalid;
    assign s_req_o[s].rready = read_s_req[s].rready;
  end
endmodule
`default_nettype wire
