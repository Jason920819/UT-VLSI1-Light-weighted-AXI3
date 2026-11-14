// Test-only adapter drives the public interfaces from the record testbench.
// Running this next to the core checks every wrapper wire on every transaction.
`default_nettype none
module axi_if_record_harness (
  input logic clk, rst_n,
  input axi3_pkg::m_req_t mq [0:1],
  output axi3_pkg::m_rsp_t mp [0:1],
  output axi3_pkg::s_req_t sq [0:1],
  input axi3_pkg::s_rsp_t sp [0:1]
);
  axi3_if #(.ID_WIDTH(2)) m_if [0:1] ();
  axi3_if #(.ID_WIDTH(3)) s_if [0:1] ();
  axi_interconnect_if_top u_wrapper(clk, rst_n, m_if, s_if);
  for (genvar p=0; p<2; p++) begin : g_port
    assign m_if[p].AWID = mq[p].aw.id;
    assign sq[p].aw.id = s_if[p].AWID;
    assign m_if[p].AWADDR = mq[p].aw.addr;
    assign sq[p].aw.addr = s_if[p].AWADDR;
    assign m_if[p].AWLEN = mq[p].aw.len;
    assign sq[p].aw.len = s_if[p].AWLEN;
    assign m_if[p].AWSIZE = mq[p].aw.size;
    assign sq[p].aw.size = s_if[p].AWSIZE;
    assign m_if[p].AWBURST = mq[p].aw.burst;
    assign sq[p].aw.burst = s_if[p].AWBURST;
    assign m_if[p].AWVALID = mq[p].awvalid;
    assign sq[p].awvalid = s_if[p].AWVALID;
    assign mp[p].awready = m_if[p].AWREADY;
    assign s_if[p].AWREADY = sp[p].awready;
    assign m_if[p].WID = mq[p].w.id;
    assign sq[p].w.id = s_if[p].WID;
    assign m_if[p].WDATA = mq[p].w.data;
    assign sq[p].w.data = s_if[p].WDATA;
    assign m_if[p].WSTRB = mq[p].w.strb;
    assign sq[p].w.strb = s_if[p].WSTRB;
    assign m_if[p].WLAST = mq[p].w.last;
    assign sq[p].w.last = s_if[p].WLAST;
    assign m_if[p].WVALID = mq[p].wvalid;
    assign sq[p].wvalid = s_if[p].WVALID;
    assign mp[p].wready = m_if[p].WREADY;
    assign s_if[p].WREADY = sp[p].wready;
    assign mp[p].b.id = m_if[p].BID;
    assign s_if[p].BID = sp[p].b.id;
    assign mp[p].b.resp = m_if[p].BRESP;
    assign s_if[p].BRESP = sp[p].b.resp;
    assign mp[p].bvalid = m_if[p].BVALID;
    assign s_if[p].BVALID = sp[p].bvalid;
    assign m_if[p].BREADY = mq[p].bready;
    assign sq[p].bready = s_if[p].BREADY;
    assign m_if[p].ARID = mq[p].ar.id;
    assign sq[p].ar.id = s_if[p].ARID;
    assign m_if[p].ARADDR = mq[p].ar.addr;
    assign sq[p].ar.addr = s_if[p].ARADDR;
    assign m_if[p].ARLEN = mq[p].ar.len;
    assign sq[p].ar.len = s_if[p].ARLEN;
    assign m_if[p].ARSIZE = mq[p].ar.size;
    assign sq[p].ar.size = s_if[p].ARSIZE;
    assign m_if[p].ARBURST = mq[p].ar.burst;
    assign sq[p].ar.burst = s_if[p].ARBURST;
    assign m_if[p].ARVALID = mq[p].arvalid;
    assign sq[p].arvalid = s_if[p].ARVALID;
    assign mp[p].arready = m_if[p].ARREADY;
    assign s_if[p].ARREADY = sp[p].arready;
    assign mp[p].r.id = m_if[p].RID;
    assign s_if[p].RID = sp[p].r.id;
    assign mp[p].r.data = m_if[p].RDATA;
    assign s_if[p].RDATA = sp[p].r.data;
    assign mp[p].r.resp = m_if[p].RRESP;
    assign s_if[p].RRESP = sp[p].r.resp;
    assign mp[p].r.last = m_if[p].RLAST;
    assign s_if[p].RLAST = sp[p].r.last;
    assign mp[p].rvalid = m_if[p].RVALID;
    assign s_if[p].RVALID = sp[p].rvalid;
    assign m_if[p].RREADY = mq[p].rready;
    assign sq[p].rready = s_if[p].RREADY;
  end
endmodule
`default_nettype wire
