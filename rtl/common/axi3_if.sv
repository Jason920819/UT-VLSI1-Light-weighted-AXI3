// Frozen baseline AXI3 subset: five independent channels, 128-bit data.
// ID_WIDTH is 2 on master-facing links and 3 on slave-facing links.
// LOCK/CACHE/PROT and other optional sidebands are outside this restricted API.
`default_nettype none
interface axi3_if #(parameter int ID_WIDTH = axi3_pkg::MASTER_ID_WIDTH);
  // AW payload and handshake signals.
  logic [ID_WIDTH-1:0] AWID;
  logic [32-1:0] AWADDR;
  logic [4-1:0] AWLEN;
  logic [3-1:0] AWSIZE;
  logic [2-1:0] AWBURST;
  logic AWVALID, AWREADY;
  // W payload and handshake signals.
  logic [ID_WIDTH-1:0] WID;
  logic [128-1:0] WDATA;
  logic [16-1:0] WSTRB;
  logic WLAST;
  logic WVALID, WREADY;
  // B payload and handshake signals.
  logic [ID_WIDTH-1:0] BID;
  logic [2-1:0] BRESP;
  logic BVALID, BREADY;
  // AR payload and handshake signals.
  logic [ID_WIDTH-1:0] ARID;
  logic [32-1:0] ARADDR;
  logic [4-1:0] ARLEN;
  logic [3-1:0] ARSIZE;
  logic [2-1:0] ARBURST;
  logic ARVALID, ARREADY;
  // R payload and handshake signals.
  logic [ID_WIDTH-1:0] RID;
  logic [128-1:0] RDATA;
  logic [2-1:0] RRESP;
  logic RLAST;
  logic RVALID, RREADY;
  // Directions are relative to the device that initiates an AXI transaction.
  modport initiator (output AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWVALID, WID, WDATA, WSTRB, WLAST, WVALID, BREADY, ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARVALID, RREADY,
    input AWREADY, WREADY, BID, BRESP, BVALID, ARREADY, RID, RDATA, RRESP, RLAST, RVALID);
  modport target (input AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWVALID, WID, WDATA, WSTRB, WLAST, WVALID, BREADY, ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARVALID, RREADY,
    output AWREADY, WREADY, BID, BRESP, BVALID, ARREADY, RID, RDATA, RRESP, RLAST, RVALID);
endinterface
`default_nettype wire
