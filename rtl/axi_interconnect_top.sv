module axi_interconnect_top #(
  parameter int unsigned NUM_MASTERS      = axi3_pkg::NUM_MASTERS,
  parameter int unsigned NUM_SLAVES       = axi3_pkg::NUM_SLAVES,
  parameter int unsigned MASTER_ID_WIDTH  = axi3_pkg::MASTER_ID_WIDTH
) (
  // Clock and reset for the fabric logic between the endpoints. The endpoints
  // themselves are clocked by their link's ACLK/ARESETn.
  input logic ACLK,
  input logic ARESETn,

  // Master-facing links: the interconnect acts as the slave on each of these.
  // Instantiate with .ID_WIDTH(MASTER_ID_WIDTH).
  axi3_intf.slave  m_if [NUM_MASTERS],

  // Slave-facing links: the interconnect acts as the master on each of these.
  // Instantiate with .ID_WIDTH(SLAVE_ID_WIDTH).
  axi3_intf.master s_if [NUM_SLAVES]
);

  // {master_index, local_id}: the interconnect prepends the master index on the
  // way out and strips it again on B/R. Must match the s_if ID_WIDTH.
  localparam int unsigned SLAVE_ID_WIDTH = $clog2(NUM_MASTERS) + MASTER_ID_WIDTH;

  localparam int unsigned ADDR_WIDTH    = axi3_pkg::ADDR_WIDTH;
  localparam int unsigned DATA_WIDTH    = axi3_pkg::DATA_WIDTH;
  localparam int unsigned NUM_BYTES     = DATA_WIDTH / 8;
  localparam int unsigned MAX_BURST_LEN = axi3_pkg::MAX_BURST_LEN;

  // ---------------------------------------------------------------------------
  // Master-facing endpoints: one slave write and one slave read endpoint per
  // master link. m_wr_* / m_rd_* are indexed by master.
  // ---------------------------------------------------------------------------

  // Write: a burst received from master m, waiting for the fabric's BRESP
  logic                       m_wr_req_valid  [NUM_MASTERS];
  logic [ADDR_WIDTH-1:0]      m_wr_req_addr   [NUM_MASTERS];
  logic [MASTER_ID_WIDTH-1:0] m_wr_req_id     [NUM_MASTERS];
  logic [3:0]                 m_wr_req_len    [NUM_MASTERS];
  axi3_pkg::ax_attr_t         m_wr_req_attr   [NUM_MASTERS];
  logic [DATA_WIDTH-1:0]      m_wr_lines      [NUM_MASTERS][MAX_BURST_LEN];
  logic [NUM_BYTES-1:0]       m_wr_strb       [NUM_MASTERS][MAX_BURST_LEN];
  logic                       m_wr_resp_valid [NUM_MASTERS];
  logic [1:0]                 m_wr_bresp      [NUM_MASTERS];
  logic                       m_wr_done       [NUM_MASTERS];

  // Read: a request received from master m, waiting for the fabric's lines
  logic                       m_rd_req_valid  [NUM_MASTERS];
  logic [ADDR_WIDTH-1:0]      m_rd_req_addr   [NUM_MASTERS];
  logic [MASTER_ID_WIDTH-1:0] m_rd_req_id     [NUM_MASTERS];
  logic [3:0]                 m_rd_req_len    [NUM_MASTERS];
  axi3_pkg::ax_attr_t         m_rd_req_attr   [NUM_MASTERS];
  logic                       m_rd_data_ready [NUM_MASTERS];
  logic [DATA_WIDTH-1:0]      m_rd_lines      [NUM_MASTERS][MAX_BURST_LEN];
  logic [1:0]                 m_rd_resp       [NUM_MASTERS][MAX_BURST_LEN];
  logic                       m_rd_done       [NUM_MASTERS];

  for (genvar m = 0; m < NUM_MASTERS; m++) begin : g_master_port
    axi_slave_write_endpoint #(
      .ID_WIDTH (MASTER_ID_WIDTH)
    ) u_wr_ep (
      .req_valid_o  (m_wr_req_valid[m]),
      .req_addr_o   (m_wr_req_addr[m]),
      .req_id_o     (m_wr_req_id[m]),
      .req_len_o    (m_wr_req_len[m]),
      .req_attr_o   (m_wr_req_attr[m]),
      .lines_o      (m_wr_lines[m]),
      .strb_o       (m_wr_strb[m]),
      .resp_valid_i (m_wr_resp_valid[m]),
      .bresp_i      (m_wr_bresp[m]),
      .done_o       (m_wr_done[m]),
      .s_if         (m_if[m])
    );

    axi_slave_read_endpoint #(
      .ID_WIDTH (MASTER_ID_WIDTH)
    ) u_rd_ep (
      .req_valid_o  (m_rd_req_valid[m]),
      .req_addr_o   (m_rd_req_addr[m]),
      .req_id_o     (m_rd_req_id[m]),
      .req_len_o    (m_rd_req_len[m]),
      .req_attr_o   (m_rd_req_attr[m]),
      .data_ready_i (m_rd_data_ready[m]),
      .lines_i      (m_rd_lines[m]),
      .resp_i       (m_rd_resp[m]),
      .done_o       (m_rd_done[m]),
      .s_if         (m_if[m])
    );
  end

  // ---------------------------------------------------------------------------
  // Slave-facing endpoints: one master write and one master read endpoint per
  // slave link. s_wr_* / s_rd_* are indexed by slave. IDs here are the wide
  // {master_index, local_id} form.
  // ---------------------------------------------------------------------------

  // Write: a burst the fabric forwards to slave s
  logic                       s_wr_data_ready [NUM_SLAVES];
  logic [DATA_WIDTH-1:0]      s_wr_lines      [NUM_SLAVES][MAX_BURST_LEN];
  logic [NUM_BYTES-1:0]       s_wr_strb       [NUM_SLAVES][MAX_BURST_LEN];
  logic [ADDR_WIDTH-1:0]      s_wr_addr       [NUM_SLAVES];
  logic [SLAVE_ID_WIDTH-1:0]  s_wr_id         [NUM_SLAVES];
  logic [3:0]                 s_wr_len        [NUM_SLAVES];
  axi3_pkg::ax_attr_t         s_wr_attr       [NUM_SLAVES];
  logic                       s_wr_idle       [NUM_SLAVES];
  logic                       s_wr_done       [NUM_SLAVES];
  logic [1:0]                 s_wr_bresp      [NUM_SLAVES];

  // Read: a request the fabric forwards to slave s
  logic                       s_rd_req        [NUM_SLAVES];
  logic [ADDR_WIDTH-1:0]      s_rd_addr       [NUM_SLAVES];
  logic [SLAVE_ID_WIDTH-1:0]  s_rd_id         [NUM_SLAVES];
  logic [3:0]                 s_rd_len        [NUM_SLAVES];
  axi3_pkg::ax_attr_t         s_rd_attr       [NUM_SLAVES];
  logic                       s_rd_idle       [NUM_SLAVES];
  logic                       s_rd_done       [NUM_SLAVES];
  logic [DATA_WIDTH-1:0]      s_rd_lines      [NUM_SLAVES][MAX_BURST_LEN];
  logic [1:0]                 s_rd_resp       [NUM_SLAVES][MAX_BURST_LEN];

  for (genvar s = 0; s < NUM_SLAVES; s++) begin : g_slave_port
    axi_master_write_endpoint #(
      .ID_WIDTH (SLAVE_ID_WIDTH)
    ) u_wr_ep (
      .data_ready_i (s_wr_data_ready[s]),
      .lines_i      (s_wr_lines[s]),
      .strb_i       (s_wr_strb[s]),
      .addr_i       (s_wr_addr[s]),
      .id_i         (s_wr_id[s]),
      .len_i        (s_wr_len[s]),
      .attr_i       (s_wr_attr[s]),
      .idle_o       (s_wr_idle[s]),
      .done_o       (s_wr_done[s]),
      .bresp_o      (s_wr_bresp[s]),
      .m_if         (s_if[s])
    );

    axi_master_read_endpoint #(
      .ID_WIDTH (SLAVE_ID_WIDTH)
    ) u_rd_ep (
      .req_i   (s_rd_req[s]),
      .addr_i  (s_rd_addr[s]),
      .id_i    (s_rd_id[s]),
      .len_i   (s_rd_len[s]),
      .attr_i  (s_rd_attr[s]),
      .idle_o  (s_rd_idle[s]),
      .done_o  (s_rd_done[s]),
      .lines_o (s_rd_lines[s]),
      .resp_o  (s_rd_resp[s]),
      .m_if    (s_if[s])
    );
  end

  // ---------------------------------------------------------------------------
  // TODO: Fabric (not implemented yet), clocked by ACLK/ARESETn:
  //   - Decode: map each m_wr_req_addr / m_rd_req_addr to a slave with
  //     axi_addr_decoder (S0_BASE, S1_BASE, ADDR_MASK). For an unmapped address,
  //     answer the master directly with RESP_DECERR (m_wr_bresp, or every
  //     m_rd_resp line) without involving a slave.
  //   - Burst bounds: check that the whole burst (INCR or WRAP, from len and
  //     attr.size) stays inside one slave window; decide how to reject it if not.
  //   - Arbitrate: one axi_arbiter per slave (round-robin) between the masters
  //     with a pending request for it. Decide whether reads and writes share it.
  //   - Forward: when a master is granted and the slave's s_*_idle is high,
  //     pulse s_wr_data_ready / s_rd_req for one cycle with addr, len, attr
  //     (unchanged), lines/strb for writes, and ID = {master_index, m_*_req_id}.
  //   - Return: on s_wr_done, send s_wr_bresp to the master named by the top
  //     bits of the ID (pulse m_wr_resp_valid with m_wr_bresp). On s_rd_done,
  //     send s_rd_lines / s_rd_resp the same way (pulse m_rd_data_ready with
  //     m_rd_lines / m_rd_resp). Keep the routed data stable on the pulse cycle.
  //   - Outstanding limit: one transaction per master, released on m_*_done.
  //     Decide one read + one write, or one total (axi_master_tracker).
  //   - Locked access (attr.lock == 2'b10): keep the slave reserved for that
  //     master until its locked sequence ends. Exclusive (2'b01) passes
  //     through; the slave answers EXOKAY.
  //   - Later?: beat interleaving between masters to the same slave, which
  //     needs the slave-facing endpoints to support several outstanding bursts.
  // Until then the endpoint inputs are tied off, so nothing is forwarded.
  // ---------------------------------------------------------------------------
  for (genvar m = 0; m < NUM_MASTERS; m++) begin : g_m_tieoff
    assign m_wr_resp_valid[m] = 1'b0;
    assign m_wr_bresp[m]      = '0;
    assign m_rd_data_ready[m] = 1'b0;
    assign m_rd_lines[m]      = '{default: '0};
    assign m_rd_resp[m]       = '{default: '0};
  end

  for (genvar s = 0; s < NUM_SLAVES; s++) begin : g_s_tieoff
    assign s_wr_data_ready[s] = 1'b0;
    assign s_wr_lines[s]      = '{default: '0};
    assign s_wr_strb[s]       = '{default: '0};
    assign s_wr_addr[s]       = '0;
    assign s_wr_id[s]         = '0;
    assign s_wr_len[s]        = '0;
    assign s_wr_attr[s]       = '0;
    assign s_rd_req[s]        = 1'b0;
    assign s_rd_addr[s]       = '0;
    assign s_rd_id[s]         = '0;
    assign s_rd_len[s]        = '0;
    assign s_rd_attr[s]       = '0;
  end

endmodule
