// Slave-side AR/R sequencer. Ports only: internals are not implemented yet.
// Constant outputs deliberately prevent handshakes.
//
// Intended behavior:
//   - Hold ARREADY high while idle. On the AR handshake, pulse req_o with the
//     AR fields on req_*_o (ARSIZE, ARBURST, ARLOCK, ARCACHE and ARPROT on
//     req_attr_o), then hold ARREADY low until done_o.
//   - On start_i, send lines_i[0..len_i] on R, one beat per cycle while RREADY
//     is high, with RID = id_i, RRESP = resp_i[beat] and RLAST on beat len_i.
//   - Pulse done_o on the handshake of the last R beat.
`default_nettype none
module axi_slave_read_seq #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::SLAVE_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN
) (
  // Read request to the endpoint: one-cycle pulse on the AR handshake
  output logic                  req_o,
  output logic [ADDR_WIDTH-1:0] req_addr_o,
  output logic [ID_WIDTH-1:0]   req_id_o,
  output logic [3:0]            req_len_o, // beats - 1
  output axi3_pkg::ax_attr_t    req_attr_o,

  // Read data from the endpoint. Fields are stable from start_i until done_o.
  input  logic                  start_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [3:0]            len_i,     // beats - 1
  input  logic [DATA_WIDTH-1:0] lines_i [MAX_BURST_LEN],
  input  logic [1:0]            resp_i  [MAX_BURST_LEN],

  // Completion: one-cycle pulse on the last R handshake
  output logic                  done_o,

  // AXI link, clocked by s_if.ACLK. Drives ARREADY and R only.
  axi3_intf.slave               s_if
);

  // TODO: (clock s_if.ACLK, reset s_if.ARESETn):
  //   - ARREADY: high while idle; req_o = ARVALID && ARREADY. ARREADY then
  //     stays low until done_o.
  //   - R beats: a beat counter 0..len_i drives RDATA = lines_i[beat],
  //     RRESP = resp_i[beat] and RLAST = (beat == len_i). RVALID is high from
  //     start_i until the RLAST handshake; advance on RVALID && RREADY.
  //   - done_o: pulse on the RLAST handshake, then return to idle.

  assign s_if.ARREADY = 1'b0;
  // RID is stable from start_i until done_o; RDATA/RRESP/RLAST/RVALID are per
  // beat (not implemented yet).
  assign s_if.RD_CHL  = '{
    RID:    id_i,
    RDATA:  '0,
    RRESP:  '0,
    RLAST:  1'b0,
    RVALID: 1'b0
  };

  assign req_o      = 1'b0;

  // AR fields straight off the bus; meaningful when req_o pulses.
  assign req_addr_o = s_if.RA_CHL.ARADDR;
  assign req_id_o   = s_if.RA_CHL.ARID;
  assign req_len_o  = s_if.RA_CHL.ARLEN;
  assign req_attr_o = '{
    size:  s_if.RA_CHL.ARSIZE,
    burst: s_if.RA_CHL.ARBURST,
    lock:  s_if.RA_CHL.ARLOCK,
    cache: s_if.RA_CHL.ARCACHE,
    prot:  s_if.RA_CHL.ARPROT
  };
  assign done_o     = 1'b0;

endmodule
`default_nettype wire
