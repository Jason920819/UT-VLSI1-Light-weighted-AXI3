// Defines the channel wire sizes for our AXI3 interconnect implementation
// If you don't want to use a feature, just don't assign or check those wires lol

package axi3_pkg;
  localparam int unsigned NUM_MASTERS = 2;
  localparam int unsigned NUM_SLAVES = 2;
  localparam int unsigned ADDR_WIDTH = 32;
  localparam int unsigned DATA_WIDTH = 128;
  localparam int unsigned NUM_DATA_BYTES = DATA_WIDTH / 8;
  localparam int unsigned MAX_BURST_LEN = 16; // AXI3: AxLEN is 4 bits, so 1-16 beats
  localparam int unsigned MASTER_ID_WIDTH = 4;
  localparam int unsigned SLAVE_ID_WIDTH = $clog2(NUM_MASTERS) + MASTER_ID_WIDTH;
    // {master_index, local_id}.

  // Response return codes
  localparam logic [1:0] RESP_OKAY = 2'b00;
  localparam logic [1:0] RESP_EXOKAY = 2'b01;
  localparam logic [1:0] RESP_SLVERR = 2'b10;
  localparam logic [1:0] RESP_DECERR = 2'b11;

  // Address-channel attributes carried with each burst: AxSIZE, AxBURST,
  // AxLOCK, AxCACHE and AxPROT. Same layout for AW and AR.
  typedef struct packed {
    logic [2:0] size;
    logic [1:0] burst;
    logic [1:0] lock;
    logic [3:0] cache;
    logic [2:0] prot;
  } ax_attr_t;

  // Proposed 64 KiB windows; forward the absolute address unchanged.
  localparam logic [31:0] S0_BASE = 32'h0000_0000;
  localparam logic [31:0] S1_BASE = 32'h0001_0000;
  localparam logic [31:0] ADDR_MASK = 32'hffff_0000;

//  // Write Address Channel
//  typedef struct packed {
//    logic [MASTER_ID_WIDTH-1:0] AWID;
//    logic [ADDR_WIDTH-1:0] AWADDR;
//    logic [3:0] AWLEN; //Burst_Len = AWLEN +1
//    logic [2:0] AWSIZE;
//    logic [1:0] AWBURST;
//    logic [1:0] AWLOCK;
//    logic [3:0] AWCACHE;
//    logic [2:0] AWPROT;
//    // logic [1-1:0] AWQOS; //AXI4
//    // logic [1-1:0] AWREGION; //AXI4
//    // logic [1-1:0] AWUSER; //AXI4
//    logic AWVALID;
//    logic AWREADY;
//  } write_addr_ch_t;

//  // Write Data Channel
//  typedef struct packed {
//    logic [MASTER_ID_WIDTH-1:0] WID;
//    logic [DATA_WIDTH-1:0] WDATA;
//    logic [NUM_DATA_BYTES-1:0] WSTRB;
//    logic WLAST;
//    // logic [1-1:0] WUSER; //AXI4
//    logic WVALID;
//    logic WREADY;
//  } write_data_ch_t;

//  // Write Response Channel
//  typedef struct packed {
//    logic [REQ_ID_WIDTH-1:0] BID;
//    logic [1:0] BRESP;
//    // logic [1-1:0] BUSER; //AXI4
//    logic BVALID;
//    logic BREADY;
//  } write_response_ch_t;

//  // Read Address Channel
//  typedef struct packed {
//    logic [MASTER_ID_WIDTH-1:0] ARID;
//    logic [ADDR_WIDTH-1:0] ARADDR;
//    logic [3:0] ARLEN; //Burst_Len = AWLEN +1
//    logic [2:0] ARSIZE;
//    logic [1:0] ARBURST;
//    logic [1:0] ARLOCK;
//    logic [3:0] ARCACHE;
//    logic [2:0] ARPROT;
//    // logic [1-1:0] ARQOS; //AXI4
//    // logic [1-1:0] ARREGION; //AXI4
//    // logic [1-1:0] ARUSER; //AXI4
//    logic ARVALID;
//    logic ARREADY;
//  } read_addr_ch_t;

//  // Read Data Channel
//  typedef struct packed {
//    logic [REQ_ID_WIDTH-1:0] RID;
//    logic [DATA_WIDTH-1:0] RDATA;
//    logic [1:0] RRESP;
//    logic RLAST;
//    // logic [1-1:0] RUSER; //AXI4
//    logic RVALID;
//    logic RREADY;
//  } read_data_ch_t;

endpackage
