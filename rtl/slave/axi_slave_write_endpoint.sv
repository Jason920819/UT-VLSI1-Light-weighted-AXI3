// Slave write endpoint: collects one write burst from axi_slave_write_seq into
// registers, shows it to the user, and sends the user's BRESP back through
// the sequencer. One write is handled at a time.
// Clocked by the link's ACLK/ARESETn.
`default_nettype none
module axi_slave_write_endpoint #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::SLAVE_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN,
  localparam int unsigned NUM_BYTES    = DATA_WIDTH / 8
) (
  // User side
  output logic                  req_valid_o,  // a received write is waiting for a response
  output logic [ADDR_WIDTH-1:0] req_addr_o,   // valid with req_valid_o
  output logic [ID_WIDTH-1:0]   req_id_o,     // valid with req_valid_o; returned as BID
  output logic [3:0]            req_len_o,    // beats - 1; valid with req_valid_o
  output axi3_pkg::ax_attr_t    req_attr_o,   // AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT; valid with req_valid_o
  output logic [DATA_WIDTH-1:0] lines_o [MAX_BURST_LEN], // valid with req_valid_o
  output logic [NUM_BYTES-1:0]  strb_o  [MAX_BURST_LEN], // byte valids per line, valid with req_valid_o
  input  logic                  resp_valid_i, // capture bresp_i; ignored unless req_valid_o
  input  logic [1:0]            bresp_i,
  output logic                  done_o,       // one-cycle pulse when the B response is accepted

  // AXI link
  axi3_intf.slave               s_if
);

  if (MAX_BURST_LEN > 16) $error("MAX_BURST_LEN exceeds the AXI3 limit of 16 beats");

  logic                  req_q;
  logic                  start_q;
  logic [ADDR_WIDTH-1:0] addr_q;
  logic [ID_WIDTH-1:0]   id_q;
  logic [3:0]            len_q;
  axi3_pkg::ax_attr_t    attr_q;
  logic [DATA_WIDTH-1:0] lines_q [MAX_BURST_LEN];
  logic [NUM_BYTES-1:0]  strb_q  [MAX_BURST_LEN];
  logic [1:0]            bresp_q;
  logic                  capture;

  logic                  seq_aw;
  logic [ADDR_WIDTH-1:0] seq_aw_addr;
  logic [ID_WIDTH-1:0]   seq_aw_id;
  logic [3:0]            seq_aw_len;
  axi3_pkg::ax_attr_t    seq_aw_attr;
  logic                  seq_beat;
  logic [3:0]            seq_beat_idx;
  logic [DATA_WIDTH-1:0] seq_beat_data;
  logic [NUM_BYTES-1:0]  seq_beat_strb;
  logic                  seq_recv_done;
  logic                  seq_done;

  assign capture = resp_valid_i && req_q;

  // req_q: from the full burst being received until the user supplies BRESP.
  // The sequencer holds AWREADY/WREADY low until done_o, so no new write
  // arrives meanwhile. start_q pulses the cycle after capture, once bresp_q
  // holds the new value.
  always_ff @(posedge s_if.ACLK or negedge s_if.ARESETn) begin
    if (!s_if.ARESETn) begin
      req_q   <= 1'b0;
      start_q <= 1'b0;
    end else begin
      start_q <= capture;
      if (seq_recv_done) req_q <= 1'b1;
      else if (capture)  req_q <= 1'b0;
    end
  end

  // Request, line and response storage is not reset: it is only read after a load.
  always_ff @(posedge s_if.ACLK) begin
    if (seq_aw) begin
      addr_q <= seq_aw_addr;
      id_q   <= seq_aw_id;
      len_q  <= seq_aw_len;
      attr_q <= seq_aw_attr;
    end
    if (seq_beat) begin
      lines_q[seq_beat_idx] <= seq_beat_data;
      strb_q[seq_beat_idx]  <= seq_beat_strb;
    end
    if (capture) begin
      bresp_q <= bresp_i;
    end
  end

  axi_slave_write_seq #(
    .ADDR_WIDTH    (ADDR_WIDTH),
    .DATA_WIDTH    (DATA_WIDTH),
    .ID_WIDTH      (ID_WIDTH),
    .MAX_BURST_LEN (MAX_BURST_LEN)
  ) u_seq (
    .aw_o        (seq_aw),
    .aw_addr_o   (seq_aw_addr),
    .aw_id_o     (seq_aw_id),
    .aw_len_o    (seq_aw_len),
    .aw_attr_o   (seq_aw_attr),
    .beat_o      (seq_beat),
    .beat_idx_o  (seq_beat_idx),
    .beat_data_o (seq_beat_data),
    .beat_strb_o (seq_beat_strb),
    .recv_done_o (seq_recv_done),
    .start_i     (start_q),
    .id_i        (id_q),
    .bresp_i     (bresp_q),
    .done_o      (seq_done),
    .s_if        (s_if)
  );

  assign req_valid_o = req_q;
  assign req_addr_o  = addr_q;
  assign req_id_o    = id_q;
  assign req_len_o   = len_q;
  assign req_attr_o  = attr_q;
  assign lines_o     = lines_q;
  assign strb_o      = strb_q;
  assign done_o      = seq_done;

endmodule
`default_nettype wire
