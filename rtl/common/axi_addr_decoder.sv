`default_nettype none
module axi_addr_decoder (
  input  logic [31:0] addr_i,
  output logic [1:0]  select_o, // One-hot S0/S1 only when hit_o is high.
  output logic        hit_o
);
  // Decode absolute addresses; a miss never selects a slave.
  import axi3_pkg::*;
  assign select_o[0] = (addr_i & ADDR_MASK) == S0_BASE;
  assign select_o[1] = (addr_i & ADDR_MASK) == S1_BASE;
  assign hit_o = |select_o;

endmodule
`default_nettype wire
