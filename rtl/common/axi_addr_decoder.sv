// Interface skeleton only: no transaction processing is implemented.
// Constant outputs deliberately prevent handshakes; see docs/interfaces.md.
`default_nettype none
module axi_addr_decoder (
  input  logic [31:0] addr_i,
  output logic [1:0]  select_o, // One-hot S0/S1 only when hit_o is high.
  output logic        hit_o
);
  // TODO: compare (addr_i & ADDR_MASK) with S0_BASE and S1_BASE.
  // The path also checks burst legality before requesting arbitration.
  assign select_o = '0;
  assign hit_o = 1'b0;
endmodule
`default_nettype wire
