// Two-entry skid buffer: one beat per clock with a registered READY.
//
// ready_o depends only on the skid register's valid flag, never on pop_i, so
// no combinational path crosses from the receiver's READY to the sender. When
// the receiver keeps up, beats pass through the head register only and a push
// and pop happen in the same cycle. When the receiver stalls, the in-flight
// beat lands in the skid register and ready_o drops on the next cycle.
//
// bad_i travels with each beat. A bad beat is held at the head; the caller
// must not pop it (the fabric leaves it there until reset).
`default_nettype none
module axi_skid_buffer #(
  parameter int unsigned WIDTH = 1
) (
  input  logic             clk,
  input  logic             rst_n,    // synchronous, active low
  input  logic             push_i,   // must only be asserted while ready_o
  input  logic [WIDTH-1:0] data_i,
  input  logic             bad_i,
  output logic             ready_o,  // registered: room for at least one beat
  input  logic             pop_i,    // must only be asserted while valid_o
  output logic             valid_o,
  output logic [WIDTH-1:0] data_o,
  output logic             bad_o
);
  logic             head_valid_q, skid_valid_q, head_bad_q, skid_bad_q;
  logic [WIDTH-1:0] head_q, skid_q;

  assign ready_o = !skid_valid_q;
  assign valid_o = head_valid_q;
  assign data_o  = head_q;
  assign bad_o   = head_bad_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      head_valid_q <= 1'b0; skid_valid_q <= 1'b0;
      head_bad_q <= 1'b0; skid_bad_q <= 1'b0;
      head_q <= '0; skid_q <= '0;
    end else if (pop_i) begin
      if (skid_valid_q) begin
        // ready_o is low, so no push can arrive this cycle.
        head_q <= skid_q; head_bad_q <= skid_bad_q;
        skid_valid_q <= 1'b0;
      end else if (push_i) begin
        head_q <= data_i; head_bad_q <= bad_i;   // pass-through: 1 beat/cycle
      end else begin
        head_valid_q <= 1'b0;
      end
    end else if (push_i) begin
      if (!head_valid_q) begin
        head_q <= data_i; head_bad_q <= bad_i; head_valid_q <= 1'b1;
      end else begin
        skid_q <= data_i; skid_bad_q <= bad_i; skid_valid_q <= 1'b1;
      end
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n) begin
    assert (!push_i || ready_o) else $error("SKID_PUSH_WHILE_FULL");
    assert (!pop_i || valid_o) else $error("SKID_POP_WHILE_EMPTY");
  end
`endif
endmodule
`default_nettype wire
