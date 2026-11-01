// Interface skeleton only: no transaction processing is implemented.
// Constant outputs deliberately prevent handshakes; see docs/interfaces.md.
`default_nettype none
module axi_arbiter (
  input  logic       clk,
  input  logic       rst_n,
  input  logic [1:0] request_i, // Eligible masters for one slave/direction.
  input  logic       release_i, // Final B or RLAST handshake for this slot.
  output logic [1:0] grant_o,   // One-hot or zero; sticky until release.
  output logic       owner_o,   // Meaningful only while owner_valid_o is high.
  output logic       owner_valid_o
);
  // TODO: implement transaction-level round robin with a next-owner bit.
  // Reset next-owner to M0. Idle: choose the preferred eligible master,
  // or the other master if preferred is absent. Keep the pointer when idle.
  // Retain grant/owner through stalls and the whole transaction.
  // On a valid release, set next-owner to the opposite of the served owner.
  // Never rotate on address/W beats; no completion-edge regrant.
  // Each slave/direction instance maintains an independent pointer.
  assign grant_o = '0;
  assign owner_o = '0;
  assign owner_valid_o = 1'b0;
endmodule
`default_nettype wire
