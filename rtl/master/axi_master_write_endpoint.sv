// Master write endpoint: captures one burst from the user into registers and
// hands it to axi_master_write_seq, which drives AW/W/B on the AXI link.
// Clocked by the link's ACLK/ARESETn.
`default_nettype none
module axi_master_write_endpoint #(
  parameter int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH      = axi3_pkg::MASTER_ID_WIDTH,
  parameter int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN,
  localparam int unsigned NUM_BYTES    = DATA_WIDTH / 8
) (
  // User side
  input  logic                  data_ready_i, // capture the inputs below; ignored unless idle_o
  input  logic [DATA_WIDTH-1:0] lines_i [MAX_BURST_LEN],
  input  logic [NUM_BYTES-1:0]  strb_i  [MAX_BURST_LEN], // byte valids per line, sent as WSTRB
  input  logic [ADDR_WIDTH-1:0] addr_i,
  input  logic [ID_WIDTH-1:0]   id_i,
  input  logic [3:0]            len_i,        // beats - 1; lines past len_i are unused
  input  axi3_pkg::ax_attr_t    attr_i,       // AWSIZE, AWBURST, AWLOCK, AWCACHE, AWPROT
  output logic                  idle_o,       // high when a new burst can be captured
  output logic                  done_o,       // one-cycle pulse when the B response arrives
  output logic [1:0]            bresp_o,      // BRESP, valid with done_o

  // AXI link
  axi3_intf.master              m_if
);

  if (MAX_BURST_LEN > 16) $error("MAX_BURST_LEN exceeds the AXI3 limit of 16 beats");

  logic                  busy_q;
  logic                  start_q;
  logic [ADDR_WIDTH-1:0] addr_q;
  logic [ID_WIDTH-1:0]   id_q;
  logic [3:0]            len_q;
  axi3_pkg::ax_attr_t    attr_q;
  logic [DATA_WIDTH-1:0] lines_q [MAX_BURST_LEN];
  logic [NUM_BYTES-1:0]  strb_q  [MAX_BURST_LEN];
  logic                  capture;
  logic                  seq_done;

  assign capture = data_ready_i && !busy_q;

  // Busy from capture until the B response. start_q pulses the cycle after
  // capture, once the burst registers below hold the new values.
  always_ff @(posedge m_if.ACLK or negedge m_if.ARESETn) begin
    if (!m_if.ARESETn) begin
      busy_q  <= 1'b0;
      start_q <= 1'b0;
    end else begin
      start_q <= capture;
      if (capture)       busy_q <= 1'b1;
      else if (seq_done) busy_q <= 1'b0;
    end
  end

  // Burst storage is not reset: it is only read after a capture.
  always_ff @(posedge m_if.ACLK) begin
    if (capture) begin
      addr_q  <= addr_i;
      id_q    <= id_i;
      len_q   <= len_i;
      attr_q  <= attr_i;
      lines_q <= lines_i;
      strb_q  <= strb_i;
    end
  end

  axi_master_write_seq #(
    .ADDR_WIDTH    (ADDR_WIDTH),
    .DATA_WIDTH    (DATA_WIDTH),
    .ID_WIDTH      (ID_WIDTH),
    .MAX_BURST_LEN (MAX_BURST_LEN)
  ) u_seq (
    .start_i (start_q),
    .addr_i  (addr_q),
    .id_i    (id_q),
    .len_i   (len_q),
    .attr_i  (attr_q),
    .lines_i (lines_q),
    .strb_i  (strb_q),
    .done_o  (seq_done),
    .bresp_o (bresp_o),
    .m_if    (m_if)
  );

  assign idle_o = !busy_q;
  assign done_o = seq_done;

endmodule
`default_nettype wire
