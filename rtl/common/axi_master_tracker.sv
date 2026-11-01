// Interface skeleton only: no transaction processing is implemented.
// Constant outputs deliberately prevent handshakes; see docs/interfaces.md.
`default_nettype none
module axi_master_tracker (
  input  logic       clk,
  input  logic       rst_n,
  input  logic [1:0] aw_request_i, // Raw AWVALID from each master.
  input  logic [1:0] ar_request_i, // Raw ARVALID from each master.
  input  logic [1:0] aw_accept_i,  // Master-side AWVALID && AWREADY.
  input  logic [1:0] ar_accept_i,  // Master-side ARVALID && ARREADY.
  input  logic [1:0] write_done_i, // Master-side BVALID && BREADY.
  input  logic [1:0] read_done_i,  // RVALID && RREADY && RLAST.
  output logic [1:0] aw_allow_o,  // Registered write reservation per master.
  output logic [1:0] ar_allow_o,  // Registered read reservation per master.
  output logic [1:0] busy_o       // Reservation OR accepted transaction.
);
  // TODO: IDLE -> RESERVED_READ/WRITE -> ACTIVE_READ/WRITE -> IDLE.
  // AW wins simultaneous requests. Reservation precedes downstream VALID.
  // Keep the chosen direction allowed through completion, never both.
  // Completion frees the master on the next cycle; no same-edge refill.
  assign aw_allow_o = '0;
  assign ar_allow_o = '0;
  assign busy_o = '0;
endmodule
`default_nettype wire
