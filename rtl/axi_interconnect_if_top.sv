// Public interface wrapper. The record-based core remains available for tools
// that do not synthesize interface/modport ports. This wrapper has no state.
`default_nettype none
module axi_interconnect_if_top (
  input logic clk,
  input logic rst_n,
  axi3_if.target m_if [0:1],
  axi3_if.initiator s_if [0:1]
);
  axi3_pkg::m_req_t mq [0:1];
  axi3_pkg::m_rsp_t mp [0:1];
  axi3_pkg::s_req_t sq [0:1];
  axi3_pkg::s_rsp_t sp [0:1];
  axi_interconnect_top u_core (.clk(clk), .rst_n(rst_n),
    .m_req_i(mq), .m_rsp_o(mp), .s_req_o(sq), .s_rsp_i(sp));
  for (genvar p=0; p<2; p++) begin : g_port
    assign mq[p].aw.id = m_if[p].AWID;
    assign s_if[p].AWID = sq[p].aw.id;
    assign mq[p].aw.addr = m_if[p].AWADDR;
    assign s_if[p].AWADDR = sq[p].aw.addr;
    assign mq[p].aw.len = m_if[p].AWLEN;
    assign s_if[p].AWLEN = sq[p].aw.len;
    assign mq[p].aw.size = m_if[p].AWSIZE;
    assign s_if[p].AWSIZE = sq[p].aw.size;
    assign mq[p].aw.burst = m_if[p].AWBURST;
    assign s_if[p].AWBURST = sq[p].aw.burst;
    assign mq[p].awvalid = m_if[p].AWVALID;
    assign s_if[p].AWVALID = sq[p].awvalid;
    assign m_if[p].AWREADY = mp[p].awready;
    assign sp[p].awready = s_if[p].AWREADY;
    assign mq[p].w.id = m_if[p].WID;
    assign s_if[p].WID = sq[p].w.id;
    assign mq[p].w.data = m_if[p].WDATA;
    assign s_if[p].WDATA = sq[p].w.data;
    assign mq[p].w.strb = m_if[p].WSTRB;
    assign s_if[p].WSTRB = sq[p].w.strb;
    assign mq[p].w.last = m_if[p].WLAST;
    assign s_if[p].WLAST = sq[p].w.last;
    assign mq[p].wvalid = m_if[p].WVALID;
    assign s_if[p].WVALID = sq[p].wvalid;
    assign m_if[p].WREADY = mp[p].wready;
    assign sp[p].wready = s_if[p].WREADY;
    assign m_if[p].BID = mp[p].b.id;
    assign sp[p].b.id = s_if[p].BID;
    assign m_if[p].BRESP = mp[p].b.resp;
    assign sp[p].b.resp = s_if[p].BRESP;
    assign m_if[p].BVALID = mp[p].bvalid;
    assign sp[p].bvalid = s_if[p].BVALID;
    assign mq[p].bready = m_if[p].BREADY;
    assign s_if[p].BREADY = sq[p].bready;
    assign mq[p].ar.id = m_if[p].ARID;
    assign s_if[p].ARID = sq[p].ar.id;
    assign mq[p].ar.addr = m_if[p].ARADDR;
    assign s_if[p].ARADDR = sq[p].ar.addr;
    assign mq[p].ar.len = m_if[p].ARLEN;
    assign s_if[p].ARLEN = sq[p].ar.len;
    assign mq[p].ar.size = m_if[p].ARSIZE;
    assign s_if[p].ARSIZE = sq[p].ar.size;
    assign mq[p].ar.burst = m_if[p].ARBURST;
    assign s_if[p].ARBURST = sq[p].ar.burst;
    assign mq[p].arvalid = m_if[p].ARVALID;
    assign s_if[p].ARVALID = sq[p].arvalid;
    assign m_if[p].ARREADY = mp[p].arready;
    assign sp[p].arready = s_if[p].ARREADY;
    assign m_if[p].RID = mp[p].r.id;
    assign sp[p].r.id = s_if[p].RID;
    assign m_if[p].RDATA = mp[p].r.data;
    assign sp[p].r.data = s_if[p].RDATA;
    assign m_if[p].RRESP = mp[p].r.resp;
    assign sp[p].r.resp = s_if[p].RRESP;
    assign m_if[p].RLAST = mp[p].r.last;
    assign sp[p].r.last = s_if[p].RLAST;
    assign m_if[p].RVALID = mp[p].rvalid;
    assign sp[p].rvalid = s_if[p].RVALID;
    assign mq[p].rready = m_if[p].RREADY;
    assign s_if[p].RREADY = sq[p].rready;
`ifndef SYNTHESIS
    initial begin
      assert ($bits(m_if[p].AWID) == axi3_pkg::MASTER_ID_WIDTH &&
              $bits(s_if[p].AWID) == axi3_pkg::SLAVE_ID_WIDTH)
        else $error("AXI_INTERFACE_WIDTH: instantiate master/slave links with 2/3-bit IDs");
    end
`endif
  end
endmodule
`default_nettype wire
