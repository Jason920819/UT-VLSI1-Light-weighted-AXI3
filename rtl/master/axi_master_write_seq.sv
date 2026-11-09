// Master-side AW/W/B sequencer. Ports only: internals are not implemented yet.
// Constant outputs deliberately prevent handshakes.
//
// Intended behavior:
//   - On start_i, issue one AW with the burst fields, taking AWSIZE, AWBURST,
//     AWLOCK, AWCACHE and AWPROT from attr_i.
//   - Send lines_i[0..len_i] on W, one beat per cycle while WREADY is high,
//     with WID = id_i, WSTRB = strb_i[beat] and WLAST on beat len_i.
//   - Hold BREADY high; on the B handshake, pulse done_o with BRESP on bresp_o.
`default_nettype none
module axi_master_write_seq #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::MASTER_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN,
  localparam int unsigned NUM_BYTES    = DATA_WIDTH / 8
) (
  // Burst request from the endpoint. Fields are stable from start_i until done_o.
  input  logic                  start_i,
  input  logic [ADDR_WIDTH-1:0] addr_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [3:0]            len_i,    // beats - 1
  input  axi3_pkg::ax_attr_t    attr_i,
  input  logic [DATA_WIDTH-1:0] lines_i [MAX_BURST_LEN],
  input  logic [NUM_BYTES-1:0]  strb_i  [MAX_BURST_LEN],

  // Completion: one-cycle pulse on the B handshake
  output logic                  done_o,
  output logic [1:0]            bresp_o,

  // AXI link, clocked by m_if.ACLK. Drives AW, W and BREADY only.
  axi3_intf.master              m_if
);

  // TODO: (clock m_if.ACLK, reset m_if.ARESETn):
  //   - AWVALID: high from start_i until the AW handshake (AWVALID && AWREADY).
  //   - W beats: a beat counter 0..len_i drives WDATA = lines_i[beat],
  //     WSTRB = strb_i[beat] and WLAST = (beat == len_i). WVALID is high from
  //     start_i until the WLAST handshake; advance on WVALID && WREADY. W may
  //     run alongside AW (AXI3 allows W before or with AW).
  //   - BREADY: high once WLAST is accepted, until the B handshake.
  //   - done_o: pulse on the B handshake, with bresp_o = BRESP that cycle.
  //   - Assertion: BID == id_i.

  // The burst fields are stable from start_i until done_o, so they drive AW
  // directly; only AWVALID needs logic (not implemented yet).
  assign m_if.WA_CHL = '{
    AWID:    id_i,
    AWADDR:  addr_i,
    AWLEN:   len_i,
    AWSIZE:  attr_i.size,
    AWBURST: attr_i.burst,
    AWLOCK:  attr_i.lock,
    AWCACHE: attr_i.cache,
    AWPROT:  attr_i.prot,
    AWVALID: 1'b0
  };
  // WID is the same stable ID; WDATA/WSTRB/WLAST/WVALID are per beat (not
  // implemented yet).
  assign m_if.WD_CHL = '{
    WID:    id_i,
    WDATA:  '0,
    WSTRB:  '0,
    WLAST:  1'b0,
    WVALID: 1'b0
  };
  assign m_if.BREADY = 1'b0;

  assign done_o  = 1'b0;
  assign bresp_o = '0;

endmodule
`default_nettype wire
