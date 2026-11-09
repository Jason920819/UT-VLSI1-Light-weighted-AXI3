// Master read endpoint: takes one read request from the user and hands it to
// axi_master_read_seq, which drives AR/R on the AXI link. Received lines are
// collected into registers and shown to the user once the burst completes.
// Clocked by the link's ACLK/ARESETn.
`default_nettype none
module axi_master_read_endpoint #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::MASTER_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN
) (
  // User side
  input  logic                  req_i,        // capture the request below; ignored unless idle_o
  input  logic [ADDR_WIDTH-1:0] addr_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [3:0]            len_i,        // beats - 1
  input  axi3_pkg::ax_attr_t    attr_i,       // ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT
  output logic                  idle_o,       // high when a new request can be captured
  output logic                  done_o,       // one-cycle pulse once all lines have arrived
  output logic [DATA_WIDTH-1:0] lines_o [MAX_BURST_LEN], // valid from done_o until the next burst's data
  output logic [1:0]            resp_o  [MAX_BURST_LEN], // RRESP per line, valid with lines_o

  // AXI link
  axi3_intf.master              m_if
);

  if (MAX_BURST_LEN > 16) $error("MAX_BURST_LEN exceeds the AXI3 limit of 16 beats");

  logic                  busy_q;
  logic                  start_q;
  logic                  done_q;
  logic [ADDR_WIDTH-1:0] addr_q;
  logic [ID_WIDTH-1:0]   id_q;
  logic [3:0]            len_q;
  axi3_pkg::ax_attr_t    attr_q;
  logic [DATA_WIDTH-1:0] lines_q [MAX_BURST_LEN];
  logic [1:0]            resp_q  [MAX_BURST_LEN];
  logic                  capture;

  logic                  seq_beat;
  logic [3:0]            seq_beat_idx;
  logic [DATA_WIDTH-1:0] seq_beat_data;
  logic [1:0]            seq_beat_resp;
  logic                  seq_done;

  assign capture = req_i && !busy_q;

  // Busy from capture until the last beat. start_q pulses the cycle after
  // capture, once the request registers below hold the new values. done_q lags
  // seq_done by a cycle so the last beat is already in lines_q.
  always_ff @(posedge m_if.ACLK or negedge m_if.ARESETn) begin
    if (!m_if.ARESETn) begin
      busy_q  <= 1'b0;
      start_q <= 1'b0;
      done_q  <= 1'b0;
    end else begin
      start_q <= capture;
      done_q  <= seq_done;
      if (capture)       busy_q <= 1'b1;
      else if (seq_done) busy_q <= 1'b0;
    end
  end

  // Request and line storage is not reset: it is only read after a load.
  always_ff @(posedge m_if.ACLK) begin
    if (capture) begin
      addr_q <= addr_i;
      id_q   <= id_i;
      len_q  <= len_i;
      attr_q <= attr_i;
    end
    if (seq_beat) begin
      lines_q[seq_beat_idx] <= seq_beat_data;
      resp_q[seq_beat_idx]  <= seq_beat_resp;
    end
  end

  axi_master_read_seq #(
    .ADDR_WIDTH    (ADDR_WIDTH),
    .DATA_WIDTH    (DATA_WIDTH),
    .ID_WIDTH      (ID_WIDTH),
    .MAX_BURST_LEN (MAX_BURST_LEN)
  ) u_seq (
    .start_i     (start_q),
    .addr_i      (addr_q),
    .id_i        (id_q),
    .len_i       (len_q),
    .attr_i      (attr_q),
    .beat_o      (seq_beat),
    .beat_idx_o  (seq_beat_idx),
    .beat_data_o (seq_beat_data),
    .beat_resp_o (seq_beat_resp),
    .done_o      (seq_done),
    .m_if        (m_if)
  );

  assign idle_o  = !busy_q;
  assign done_o  = done_q;
  assign lines_o = lines_q;
  assign resp_o  = resp_q;

endmodule
`default_nettype wire
