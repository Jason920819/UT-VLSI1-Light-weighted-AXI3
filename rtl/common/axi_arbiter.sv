`default_nettype none
module axi_arbiter #(
  parameter bit FAST_HANDOFF = 1'b0
) (
  input  logic       clk,
  input  logic       rst_n,
  input  logic [1:0] request_i, // Eligible masters for one slave/direction.
  input  logic       release_i, // Final B or RLAST handshake for this slot.
  output logic [1:0] grant_o,   // One-hot or zero; sticky until release.
  output logic       owner_o,   // Meaningful only while owner_valid_o is high.
  output logic       owner_valid_o
);
  logic owner_q, valid_q, next_q;
  // The registered grant cannot change when a new contender arrives.
  assign owner_o = owner_q;
  assign owner_valid_o = rst_n && valid_q;
  assign grant_o = owner_valid_o ? (2'b01 << owner_q) : 2'b00;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      owner_q <= 1'b0;
      valid_q <= 1'b0;
      next_q <= 1'b0;
    end else if (valid_q) begin
      // Rotate only after the final response, never on an address or data beat.
      if (release_i) begin
        next_q <= ~owner_q;
        // The old owner's request may still describe the completing address.
        // Only the other already eligible master can take the slot directly.
        if (FAST_HANDOFF && request_i[~owner_q]) begin
          owner_q <= ~owner_q;
          valid_q <= 1'b1;
        end else valid_q <= 1'b0;
      end
    end else if (|request_i) begin
      owner_q <= request_i[next_q] ? next_q : ~next_q;
      valid_q <= 1'b1;
    end
  end

endmodule
`default_nettype wire
