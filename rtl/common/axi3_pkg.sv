// Shared wire-format contract for the restricted AXI3 baseline.
package axi3_pkg;
  localparam int unsigned NUM_MASTERS = 2;
  localparam int unsigned NUM_SLAVES = 2;
  localparam int unsigned ADDR_WIDTH = 32;
  localparam int unsigned DATA_WIDTH = 128; // Confirmed: 16 bytes per beat.
  localparam int unsigned MASTER_ID_WIDTH = 2; // Frozen baseline local ID width.
  localparam int unsigned SLAVE_ID_WIDTH = 3;  // {master_index, local_id}.
`ifdef AXI3_MAX_BURST_BEATS
  localparam int MAX_SUCCESS_BEATS = `AXI3_MAX_BURST_BEATS;
`else
  localparam int MAX_SUCCESS_BEATS = 2;
`endif
  localparam logic [1:0] BURST_INCR = 2'b01;
  localparam logic [2:0] SIZE_FULL = 3'b100; // Full-width 16-byte transfer.
  localparam logic [1:0] RESP_OKAY = 2'b00;
  localparam logic [1:0] RESP_SLVERR = 2'b10;
  localparam logic [1:0] RESP_DECERR = 2'b11;
  // Frozen baseline 64 KiB windows; forward the absolute address unchanged.
  localparam logic [31:0] S0_BASE = 32'h0000_0000;
  localparam logic [31:0] S1_BASE = 32'h0001_0000;
  localparam logic [31:0] ADDR_MASK = 32'hffff_0000;
  typedef struct packed {
    logic [MASTER_ID_WIDTH-1:0] id;
    logic [ADDR_WIDTH-1:0] addr;
    logic [4-1:0] len;
    logic [3-1:0] size;
    logic [2-1:0] burst;
  } m_a_t;
  typedef struct packed {
    logic [MASTER_ID_WIDTH-1:0] id;
    logic [DATA_WIDTH-1:0] data;
    logic [DATA_WIDTH/8-1:0] strb;
    logic last;
  } m_w_t;
  typedef struct packed {
    logic [MASTER_ID_WIDTH-1:0] id;
    logic [2-1:0] resp;
  } m_b_t;
  typedef struct packed {
    logic [MASTER_ID_WIDTH-1:0] id;
    logic [DATA_WIDTH-1:0] data;
    logic [2-1:0] resp;
    logic last;
  } m_r_t;
  typedef struct packed {
    logic [SLAVE_ID_WIDTH-1:0] id;
    logic [ADDR_WIDTH-1:0] addr;
    logic [4-1:0] len;
    logic [3-1:0] size;
    logic [2-1:0] burst;
  } s_a_t;
  typedef struct packed {
    logic [SLAVE_ID_WIDTH-1:0] id;
    logic [DATA_WIDTH-1:0] data;
    logic [DATA_WIDTH/8-1:0] strb;
    logic last;
  } s_w_t;
  typedef struct packed {
    logic [SLAVE_ID_WIDTH-1:0] id;
    logic [2-1:0] resp;
  } s_b_t;
  typedef struct packed {
    logic [SLAVE_ID_WIDTH-1:0] id;
    logic [DATA_WIDTH-1:0] data;
    logic [2-1:0] resp;
    logic last;
  } s_r_t;
  // Request bundle: source-to-destination direction at either boundary.
  // AW and AR share the address type; W.id is the AXI3 WID.
  typedef struct packed {
    m_a_t aw;
    logic awvalid;
    m_w_t w;
    logic wvalid;
    logic bready;
    m_a_t ar;
    logic arvalid;
    logic rready;
  } m_req_t;
  typedef struct packed {
    logic awready;
    logic wready;
    m_b_t b;
    logic bvalid;
    logic arready;
    m_r_t r;
    logic rvalid;
  } m_rsp_t;
  typedef struct packed {
    s_a_t aw;
    logic awvalid;
    s_w_t w;
    logic wvalid;
    logic bready;
    s_a_t ar;
    logic arvalid;
    logic rready;
  } s_req_t;
  typedef struct packed {
    logic awready;
    logic wready;
    s_b_t b;
    logic bvalid;
    logic arready;
    s_r_t r;
    logic rvalid;
  } s_rsp_t;
  // Address rules are shared by read and write, so their error policies agree.
  function automatic logic address_mapped(input logic [31:0] addr);
    return ((addr & ADDR_MASK) == S0_BASE) || ((addr & ADDR_MASK) == S1_BASE);
  endfunction
  function automatic logic address_supported(input m_a_t a);
    logic [32:0] last_byte;
    if (MAX_SUCCESS_BEATS == 2) begin
    // For mapped, 16-byte-aligned one/two-beat INCR requests, a
    // two-beat burst crosses a 4 KiB boundary only at page offset FF0.
    // Staying within that page also stays within the 64 KiB slave window
    // and the mapped 32-bit address range. No wide end-address adder is needed.
    return address_mapped(a.addr) && (a.len <= 4'd1) &&
      (a.size == SIZE_FULL) && (a.burst == BURST_INCR) &&
      (a.addr[3:0] == 4'd0) &&
      !((a.len == 4'd1) && (a.addr[11:4] == 8'hff));
    end
    last_byte = {1'b0,a.addr} + (({29'd0,a.len}+33'd1) << 4) - 33'd1;
    return address_mapped(a.addr) && (int'(a.len) < MAX_SUCCESS_BEATS) &&
      (a.size == SIZE_FULL) && (a.burst == BURST_INCR) &&
      (a.addr[3:0] == 4'd0) && !last_byte[32] &&
      (last_byte[31:16] == a.addr[31:16]) &&
      (last_byte[31:12] == a.addr[31:12]);
  endfunction
  function automatic logic [1:0] address_error(input m_a_t a);
    // Unmapped start addresses are decode errors. Mapped but unsupported
    // size/alignment/burst/boundary requests are rejected with SLVERR.
    return address_mapped(a.addr) ? RESP_SLVERR : RESP_DECERR;
  endfunction
endpackage
