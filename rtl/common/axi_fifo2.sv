// Two-entry pointer FIFO: one beat per clock with a registered READY.
//
// ready_o depends only on registered valid flags, so no combinational path
// crosses from the receiver's READY to the sender. The free write slot
// captures data_i on every cycle, whether or not a beat is pushed; only the
// valid flags and pointers depend on push_i/pop_i. The wide data registers'
// load conditions therefore come from registered state alone, and late
// handshake signals fan out to a few control flops instead of every data bit.
// Capturing into a free slot is harmless: it is not valid, so it is never read.
//
// bad_i travels with each beat. A bad beat is held at the head; the caller
// must not pop it (the fabric leaves it there until reset).
//
// RESET_DATA = 1 clears the data registers on reset (as the frozen baseline
// does). RESET_DATA = 0 resets only valid flags and pointers; data_o is then
// undefined until the first beat is written, which AXI permits because
// payloads are only meaningful while VALID is high.
`default_nettype none
module axi_fifo2 #(
  parameter int unsigned WIDTH = 1,
  parameter bit          RESET_DATA = 1'b0
) (
  input  logic             clk,
  input  logic             rst_n,    // synchronous, active low
  input  logic             push_i,   // must only be asserted while ready_o
  input  logic [WIDTH-1:0] data_i,
  input  logic             bad_i,
  output logic             ready_o,  // registered: at least one free entry
  input  logic             pop_i,    // must only be asserted while valid_o
  output logic             valid_o,
  output logic [WIDTH-1:0] data_o,
  output logic             bad_o
);
  logic [WIDTH-1:0] entry_data [0:1];
  logic [1:0]       entry_bad, valid_q;
  logic             wptr_q, rptr_q;

  assign ready_o = !(valid_q[0] && valid_q[1]);
  assign valid_o = valid_q[rptr_q];
  assign data_o  = entry_data[rptr_q];   // output mux; select is a register
  assign bad_o   = entry_bad[rptr_q];

  // Control: the only state that depends on push_i/pop_i.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      valid_q <= '0; wptr_q <= 1'b0; rptr_q <= 1'b0;
    end else begin
      if (push_i) begin valid_q[wptr_q] <= 1'b1; wptr_q <= ~wptr_q; end
      if (pop_i)  begin valid_q[rptr_q] <= 1'b0; rptr_q <= ~rptr_q; end
    end
  end

  // Data: each entry loads from data_i whenever it is the free write slot.
  for (genvar i = 0; i < 2; i++) begin : g_entry
    logic [WIDTH-1:0] data_q;
    logic             bad_q, load;
    assign load = !valid_q[i] && (wptr_q == 1'(i));
    assign entry_data[i] = data_q;
    assign entry_bad[i]  = bad_q;
    if (RESET_DATA) begin : g_reset
      always_ff @(posedge clk) begin
        if (!rst_n) begin
          data_q <= '0; bad_q <= 1'b0;
        end else if (load) begin
          data_q <= data_i; bad_q <= bad_i;
        end
      end
    end else begin : g_no_reset
      always_ff @(posedge clk) begin
        if (load) begin
          data_q <= data_i; bad_q <= bad_i;
        end
      end
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk) if (rst_n) begin
    assert (!push_i || ready_o) else $error("FIFO_PUSH_WHILE_FULL");
    assert (!pop_i || valid_o) else $error("FIFO_POP_WHILE_EMPTY");
  end
`endif
endmodule
`default_nettype wire
