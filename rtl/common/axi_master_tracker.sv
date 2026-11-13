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
  typedef enum logic [2:0] {IDLE, WRITE_RESERVED, WRITE_ACTIVE,
                            READ_RESERVED, READ_ACTIVE} state_t;
  state_t state_q [0:1];
  logic [1:0] prefer_read_q;
  for (genvar m=0; m<2; m++) begin : g_master
    // A reservation is taken before the path can offer a downstream VALID.
    assign aw_allow_o[m] = rst_n && ((state_q[m] == WRITE_RESERVED) ||
                                               (state_q[m] == WRITE_ACTIVE));
    assign ar_allow_o[m] = rst_n && ((state_q[m] == READ_RESERVED) ||
                                               (state_q[m] == READ_ACTIVE));
    assign busy_o[m] = rst_n && (state_q[m] != IDLE);
    always_ff @(posedge clk) begin
      if (!rst_n) begin
        state_q[m] <= IDLE;
        prefer_read_q[m] <= 1'b0;
      end
      else case (state_q[m])
        IDLE: begin
          // Only an idle tie uses this preference. A later opposite request
          // cannot cancel a reservation or change a stalled address offer.
          if (aw_request_i[m] && ar_request_i[m])
            state_q[m] <= prefer_read_q[m] ? READ_RESERVED : WRITE_RESERVED;
          else if (aw_request_i[m]) state_q[m] <= WRITE_RESERVED;
          else if (ar_request_i[m]) state_q[m] <= READ_RESERVED;
        end
        WRITE_RESERVED: if (aw_accept_i[m]) state_q[m] <= WRITE_ACTIVE;
        WRITE_ACTIVE: if (write_done_i[m]) begin
          state_q[m] <= IDLE;
          prefer_read_q[m] <= 1'b1;
        end
        READ_RESERVED: if (ar_accept_i[m]) state_q[m] <= READ_ACTIVE;
        READ_ACTIVE: if (read_done_i[m]) begin
          state_q[m] <= IDLE;
          prefer_read_q[m] <= 1'b0;
        end
        default: state_q[m] <= IDLE;
      endcase
    end
  end

endmodule
`default_nettype wire
