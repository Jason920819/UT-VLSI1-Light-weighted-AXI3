// Master-side AR/R sequencer. Ports only: internals are not implemented yet.
// Constant outputs deliberately prevent handshakes.
//
// Intended behavior:
//   - On start_i, issue one AR with the burst fields, taking ARSIZE, ARBURST,
//     ARLOCK, ARCACHE and ARPROT from attr_i.
//   - Hold RREADY high once AR is accepted. On each R handshake, pulse beat_o
//     with the beat index, RDATA and RRESP on beat_*_o.
//   - On the RLAST handshake, pulse done_o in the same cycle as that beat_o.
`default_nettype none
module axi_master_read_seq #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::MASTER_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN
) (
  // Burst request from the endpoint. Fields are stable from start_i until done_o.
  input  logic                  start_i,
  input  logic [ADDR_WIDTH-1:0] addr_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [3:0]            len_i,       // beats - 1
  input  axi3_pkg::ax_attr_t    attr_i,

  // Received beats to the endpoint: one-cycle pulse per R handshake
  output logic                  beat_o,
  output logic [3:0]            beat_idx_o,
  output logic [DATA_WIDTH-1:0] beat_data_o,
  output logic [1:0]            beat_resp_o,

  // Completion: one-cycle pulse with the last beat_o
  output logic                  done_o,

  // AXI link, clocked by m_if.ACLK. Drives AR and RREADY only.
  axi3_intf.master              m_if
);

  // TODO: (clock m_if.ACLK, reset m_if.ARESETn):
  //   - ARVALID: high from start_i until the AR handshake (ARVALID && ARREADY).
  //   - RREADY: high once AR is accepted, until the RLAST handshake.
  //   - Beats: on each R handshake, beat_o = 1, beat_idx_o = beat counter,
  //     beat_data_o = RDATA, beat_resp_o = RRESP; advance the counter.
  //   - done_o: pulse on the RLAST handshake (same cycle as its beat_o).
  //   - Assertions: RID == id_i, and RLAST arrives on beat len_i.

  // The burst fields are stable from start_i until done_o, so they drive AR
  // directly; only ARVALID needs logic (not implemented yet).
  assign m_if.RA_CHL = '{
    ARID:    id_i,
    ARADDR:  addr_i,
    ARLEN:   len_i,
    ARSIZE:  attr_i.size,
    ARBURST: attr_i.burst,
    ARLOCK:  attr_i.lock,
    ARCACHE: attr_i.cache,
    ARPROT:  attr_i.prot,
    ARVALID: 1'b0
  };
  assign m_if.RREADY = 1'b0;

  assign beat_o      = 1'b0;
  assign beat_idx_o  = '0;
  assign beat_data_o = '0;
  assign beat_resp_o = '0;
  assign done_o      = 1'b0;

endmodule
`default_nettype wire
