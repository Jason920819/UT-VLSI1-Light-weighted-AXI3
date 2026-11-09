// Slave-side AW/W/B sequencer. Ports only: internals are not implemented yet.
// Constant outputs deliberately prevent handshakes.
//
// Intended behavior:
//   - Hold AWREADY and WREADY high while idle. AXI3 allows W beats to arrive
//     before their AW, so accept both independently:
//       - on the AW handshake, pulse aw_o with the AW fields on aw_*_o
//         (AWSIZE, AWBURST, AWLOCK, AWCACHE and AWPROT on aw_attr_o);
//       - on each W handshake, pulse beat_o with the beat index, WDATA and
//         WSTRB on beat_*_o (index counts from 0 until WLAST).
//     Drop each READY once its part (AW, or the WLAST beat) is accepted.
//   - Once both AW and WLAST are accepted, pulse recv_done_o and keep AWREADY
//     and WREADY low until done_o.
//   - On start_i, send B with BID = id_i and BRESP = bresp_i; pulse done_o on
//     the B handshake.
`default_nettype none
module axi_slave_write_seq #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::SLAVE_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN,
  localparam int unsigned NUM_BYTES    = DATA_WIDTH / 8
) (
  // Write address to the endpoint: one-cycle pulse on the AW handshake
  output logic                  aw_o,
  output logic [ADDR_WIDTH-1:0] aw_addr_o,
  output logic [ID_WIDTH-1:0]   aw_id_o,
  output logic [3:0]            aw_len_o,    // beats - 1
  output axi3_pkg::ax_attr_t    aw_attr_o,

  // Write beats to the endpoint: one-cycle pulse per W handshake
  output logic                  beat_o,
  output logic [3:0]            beat_idx_o,
  output logic [DATA_WIDTH-1:0] beat_data_o,
  output logic [NUM_BYTES-1:0]  beat_strb_o,

  // One-cycle pulse once both AW and the WLAST beat have been accepted
  output logic                  recv_done_o,

  // Write response from the endpoint. Fields are stable from start_i until done_o.
  input  logic                  start_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [1:0]            bresp_i,

  // Completion: one-cycle pulse on the B handshake
  output logic                  done_o,

  // AXI link, clocked by s_if.ACLK. Drives AWREADY, WREADY and B only.
  axi3_intf.slave               s_if
);

  // TODO: (clock s_if.ACLK, reset s_if.ARESETn):
  //   - AWREADY: high until AW is received; aw_o = AWVALID && AWREADY.
  //   - WREADY: high until WLAST is received; beat_o = WVALID && WREADY, with
  //     beat_idx_o = beat counter (bounded at MAX_BURST_LEN - 1) and
  //     beat_data_o / beat_strb_o = WDATA / WSTRB.
  //   - Track "AW received" and "WLAST received" separately, since either can
  //     finish last. recv_done_o pulses when the second one completes; both
  //     READYs then stay low until done_o.
  //   - BVALID: high from start_i until the B handshake; done_o pulses on it,
  //     then clear the received flags.
  //   - Assertions: WID == AWID, and the beat count == AWLEN + 1.

  assign s_if.AWREADY = 1'b0;
  assign s_if.WREADY  = 1'b0;
  // BID and BRESP are stable from start_i until done_o, so they drive B
  // directly; only BVALID needs logic (not implemented yet).
  assign s_if.WR_CHL  = '{
    BID:    id_i,
    BRESP:  bresp_i,
    BVALID: 1'b0
  };

  assign aw_o        = 1'b0;

  // AW fields straight off the bus; meaningful when aw_o pulses.
  assign aw_addr_o   = s_if.WA_CHL.AWADDR;
  assign aw_id_o     = s_if.WA_CHL.AWID;
  assign aw_len_o    = s_if.WA_CHL.AWLEN;
  assign aw_attr_o   = '{
    size:  s_if.WA_CHL.AWSIZE,
    burst: s_if.WA_CHL.AWBURST,
    lock:  s_if.WA_CHL.AWLOCK,
    cache: s_if.WA_CHL.AWCACHE,
    prot:  s_if.WA_CHL.AWPROT
  };
  assign beat_o      = 1'b0;
  assign beat_idx_o  = '0;
  assign beat_data_o = '0;
  assign beat_strb_o = '0;
  assign recv_done_o = 1'b0;
  assign done_o      = 1'b0;

endmodule
`default_nettype wire
