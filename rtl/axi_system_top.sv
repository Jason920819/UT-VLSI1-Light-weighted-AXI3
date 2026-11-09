// System top: master devices -> master endpoints -> interconnect -> slave
// endpoints -> slave devices, and back. Each device talks to its endpoints'
// user-side signals; the endpoints carry the AXI3 links to the interconnect.
`default_nettype none
module axi_system_top #(
  parameter int unsigned NUM_MASTERS     = axi3_pkg::NUM_MASTERS,
  parameter int unsigned NUM_SLAVES      = axi3_pkg::NUM_SLAVES,
  parameter int unsigned MASTER_ID_WIDTH = axi3_pkg::MASTER_ID_WIDTH
) (
  input logic ACLK,
  input logic ARESETn
);

  // {master_index, local_id}, as seen on the slave-facing links
  localparam int unsigned SLAVE_ID_WIDTH = $clog2(NUM_MASTERS) + MASTER_ID_WIDTH;

  localparam int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH;
  localparam int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH;
  localparam int unsigned NUM_BYTES     = DATA_WIDTH / 8;
  localparam int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN;

  // AXI3 links: master endpoints <-> interconnect, interconnect <-> slave endpoints
  axi3_intf #(.ID_WIDTH(MASTER_ID_WIDTH)) m_if [NUM_MASTERS] (.ACLK(ACLK), .ARESETn(ARESETn));
  axi3_intf #(.ID_WIDTH(SLAVE_ID_WIDTH))  s_if [NUM_SLAVES]  (.ACLK(ACLK), .ARESETn(ARESETn));

  axi_interconnect_top #(
    .NUM_MASTERS     (NUM_MASTERS),
    .NUM_SLAVES      (NUM_SLAVES),
    .MASTER_ID_WIDTH (MASTER_ID_WIDTH)
  ) u_interconnect (
    .ACLK    (ACLK),
    .ARESETn (ARESETn),
    .m_if    (m_if),
    .s_if    (s_if)
  );

  // ---------------------------------------------------------------------------
  // Masters: one write and one read endpoint per master device
  // ---------------------------------------------------------------------------
  for (genvar m = 0; m < NUM_MASTERS; m++) begin : g_master

    // Write endpoint user side
    logic                       wr_data_ready;
    logic [DATA_WIDTH-1:0]      wr_lines [MAX_BURST_LEN];
    logic [NUM_BYTES-1:0]       wr_strb  [MAX_BURST_LEN];
    logic [ADDR_WIDTH-1:0]      wr_addr;
    logic [MASTER_ID_WIDTH-1:0] wr_id;
    logic [3:0]                 wr_len;
    axi3_pkg::ax_attr_t         wr_attr;
    logic                       wr_idle;
    logic                       wr_done;
    logic [1:0]                 wr_bresp;

    // Read endpoint user side
    logic                       rd_req;
    logic [ADDR_WIDTH-1:0]      rd_addr;
    logic [MASTER_ID_WIDTH-1:0] rd_id;
    logic [3:0]                 rd_len;
    axi3_pkg::ax_attr_t         rd_attr;
    logic                       rd_idle;
    logic                       rd_done;
    logic [DATA_WIDTH-1:0]      rd_lines [MAX_BURST_LEN];
    logic [1:0]                 rd_resp  [MAX_BURST_LEN];

    axi_master_write_endpoint #(
      .ID_WIDTH (MASTER_ID_WIDTH)
    ) u_wr_ep (
      .data_ready_i (wr_data_ready),
      .lines_i      (wr_lines),
      .strb_i       (wr_strb),
      .addr_i       (wr_addr),
      .id_i         (wr_id),
      .len_i        (wr_len),
      .attr_i       (wr_attr),
      .idle_o       (wr_idle),
      .done_o       (wr_done),
      .bresp_o      (wr_bresp),
      .m_if         (m_if[m])
    );

    axi_master_read_endpoint #(
      .ID_WIDTH (MASTER_ID_WIDTH)
    ) u_rd_ep (
      .req_i   (rd_req),
      .addr_i  (rd_addr),
      .id_i    (rd_id),
      .len_i   (rd_len),
      .attr_i  (rd_attr),
      .idle_o  (rd_idle),
      .done_o  (rd_done),
      .lines_o (rd_lines),
      .resp_o  (rd_resp),
      .m_if    (m_if[m])
    );

    // TODO: instantiate master device m here. It drives wr_data_ready,
    // wr_lines, wr_strb, wr_addr, wr_id, wr_len, wr_attr, rd_req, rd_addr,
    // rd_id, rd_len and rd_attr, and receives wr_idle, wr_done, wr_bresp,
    // rd_idle, rd_done, rd_lines and rd_resp. Remove the tie-offs below once
    // it is connected.
    assign wr_data_ready = 1'b0;
    assign wr_lines      = '{default: '0};
    assign wr_strb       = '{default: '0};
    assign wr_addr       = '0;
    assign wr_id         = '0;
    assign wr_len        = '0;
    assign wr_attr       = '0;
    assign rd_req        = 1'b0;
    assign rd_addr       = '0;
    assign rd_id         = '0;
    assign rd_len        = '0;
    assign rd_attr       = '0;
  end

  // ---------------------------------------------------------------------------
  // Slaves: one write and one read endpoint per slave device
  // ---------------------------------------------------------------------------
  for (genvar s = 0; s < NUM_SLAVES; s++) begin : g_slave

    // Write endpoint user side
    logic                      wr_req_valid;
    logic [ADDR_WIDTH-1:0]     wr_req_addr;
    logic [SLAVE_ID_WIDTH-1:0] wr_req_id;
    logic [3:0]                wr_req_len;
    axi3_pkg::ax_attr_t        wr_req_attr;
    logic [DATA_WIDTH-1:0]     wr_lines [MAX_BURST_LEN];
    logic [NUM_BYTES-1:0]      wr_strb  [MAX_BURST_LEN];
    logic                      wr_resp_valid;
    logic [1:0]                wr_bresp;
    logic                      wr_done;

    // Read endpoint user side
    logic                      rd_req_valid;
    logic [ADDR_WIDTH-1:0]     rd_req_addr;
    logic [SLAVE_ID_WIDTH-1:0] rd_req_id;
    logic [3:0]                rd_req_len;
    axi3_pkg::ax_attr_t        rd_req_attr;
    logic                      rd_data_ready;
    logic [DATA_WIDTH-1:0]     rd_lines [MAX_BURST_LEN];
    logic [1:0]                rd_resp  [MAX_BURST_LEN];
    logic                      rd_done;

    axi_slave_write_endpoint #(
      .ID_WIDTH (SLAVE_ID_WIDTH)
    ) u_wr_ep (
      .req_valid_o  (wr_req_valid),
      .req_addr_o   (wr_req_addr),
      .req_id_o     (wr_req_id),
      .req_len_o    (wr_req_len),
      .req_attr_o   (wr_req_attr),
      .lines_o      (wr_lines),
      .strb_o       (wr_strb),
      .resp_valid_i (wr_resp_valid),
      .bresp_i      (wr_bresp),
      .done_o       (wr_done),
      .s_if         (s_if[s])
    );

    axi_slave_read_endpoint #(
      .ID_WIDTH (SLAVE_ID_WIDTH)
    ) u_rd_ep (
      .req_valid_o  (rd_req_valid),
      .req_addr_o   (rd_req_addr),
      .req_id_o     (rd_req_id),
      .req_len_o    (rd_req_len),
      .req_attr_o   (rd_req_attr),
      .data_ready_i (rd_data_ready),
      .lines_i      (rd_lines),
      .resp_i       (rd_resp),
      .done_o       (rd_done),
      .s_if         (s_if[s])
    );

    // TODO: instantiate slave device s here (e.g. a memory). It receives
    // wr_req_valid, wr_req_addr, wr_req_id, wr_req_len, wr_req_attr, wr_lines,
    // wr_strb, wr_done, rd_req_valid, rd_req_addr, rd_req_id, rd_req_len,
    // rd_req_attr and rd_done, and drives wr_resp_valid, wr_bresp, rd_data_ready, rd_lines and rd_resp.
    // Remove the tie-offs below once it is connected.
    assign wr_resp_valid = 1'b0;
    assign wr_bresp      = '0;
    assign rd_data_ready = 1'b0;
    assign rd_lines      = '{default: '0};
    assign rd_resp       = '{default: '0};
  end

endmodule
`default_nettype wire
