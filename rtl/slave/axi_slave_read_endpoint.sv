// Slave read endpoint: shows each accepted read request to the user, captures
// the user's lines into registers and hands them to axi_slave_read_seq, which
// drives AR/R on the AXI link. One read is handled at a time.
// Clocked by the link's ACLK/ARESETn.
`default_nettype none
module axi_slave_read_endpoint #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::SLAVE_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN
) (
  // User side
  output logic                  req_valid_o,  // a read request is waiting for data
  output logic [ADDR_WIDTH-1:0] req_addr_o,   // valid with req_valid_o
  output logic [ID_WIDTH-1:0]   req_id_o,     // valid with req_valid_o; returned as RID
  output logic [3:0]            req_len_o,    // beats - 1; valid with req_valid_o
  output axi3_pkg::ax_attr_t    req_attr_o,   // ARSIZE, ARBURST, ARLOCK, ARCACHE, ARPROT; valid with req_valid_o
  input  logic                  data_ready_i, // capture the inputs below; ignored unless req_valid_o
  input  logic [DATA_WIDTH-1:0] lines_i [MAX_BURST_LEN],
  input  logic [1:0]            resp_i  [MAX_BURST_LEN], // RRESP per line
  output logic                  done_o,       // one-cycle pulse when the last R beat is accepted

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
  logic [1:0]            resp_q  [MAX_BURST_LEN];
  logic                  capture;

  logic                  seq_req;
  logic [ADDR_WIDTH-1:0] seq_req_addr;
  logic [ID_WIDTH-1:0]   seq_req_id;
  logic [3:0]            seq_req_len;
  axi3_pkg::ax_attr_t    seq_req_attr;
  logic                  seq_done;

  assign capture = data_ready_i && req_q;

  // req_q: from the AR handshake until the user supplies data. The sequencer
  // holds ARREADY low until done_o, so no new request arrives meanwhile.
  // start_q pulses the cycle after capture, once the line registers below hold
  // the new values.
  always_ff @(posedge s_if.ACLK or negedge s_if.ARESETn) begin
    if (!s_if.ARESETn) begin
      req_q   <= 1'b0;
      start_q <= 1'b0;
    end else begin
      start_q <= capture;
      if (seq_req)      req_q <= 1'b1;
      else if (capture) req_q <= 1'b0;
    end
  end

  // Request and line storage is not reset: it is only read after a load.
  always_ff @(posedge s_if.ACLK) begin
    if (seq_req) begin
      addr_q <= seq_req_addr;
      id_q   <= seq_req_id;
      len_q  <= seq_req_len;
      attr_q <= seq_req_attr;
    end
    if (capture) begin
      lines_q <= lines_i;
      resp_q  <= resp_i;
    end
  end

  axi_slave_read_seq #(
    .ADDR_WIDTH    (ADDR_WIDTH),
    .DATA_WIDTH    (DATA_WIDTH),
    .ID_WIDTH      (ID_WIDTH),
    .MAX_BURST_LEN (MAX_BURST_LEN)
  ) u_seq (
    .req_o      (seq_req),
    .req_addr_o (seq_req_addr),
    .req_id_o   (seq_req_id),
    .req_len_o  (seq_req_len),
    .req_attr_o (seq_req_attr),
    .start_i    (start_q),
    .id_i       (id_q),
    .len_i      (len_q),
    .lines_i    (lines_q),
    .resp_i     (resp_q),
    .done_o     (seq_done),
    .s_if       (s_if)
  );

  assign req_valid_o = req_q;
  assign req_addr_o  = addr_q;
  assign req_id_o    = id_q;
  assign req_len_o   = len_q;
  assign req_attr_o  = attr_q;
  assign done_o      = seq_done;

endmodule
`default_nettype wire
