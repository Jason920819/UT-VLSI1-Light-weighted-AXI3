// AXI3 bus interface. One instance is one AXI3 link between a master and a slave.
// ID_WIDTH is a parameter so the master-facing links (MASTER_ID_WIDTH) and the
// slave-facing links (SLAVE_ID_WIDTH) can share this definition.
// Compile after axi3_pkg.sv.

interface axi3_intf #(
  parameter int unsigned ADDR_WIDTH = axi3_pkg::ADDR_WIDTH,
  parameter int unsigned DATA_WIDTH = axi3_pkg::DATA_WIDTH,
  parameter int unsigned ID_WIDTH   = axi3_pkg::MASTER_ID_WIDTH
) (
  input logic ACLK,
  input logic ARESETn
);

  localparam int unsigned NUM_DATA_BYTES = DATA_WIDTH / 8;

  // Write Address Channel
  typedef struct packed {
    logic [ID_WIDTH-1:0] AWID;
    logic [ADDR_WIDTH-1:0] AWADDR;
    logic [3:0] AWLEN; //Burst_Len = AWLEN +1
    logic [2:0] AWSIZE;
    logic [1:0] AWBURST;
    logic [1:0] AWLOCK;
    logic [3:0] AWCACHE;
    logic [2:0] AWPROT;
    // logic [1-1:0] AWQOS; //AXI4
    // logic [1-1:0] AWREGION; //AXI4
    // logic [1-1:0] AWUSER; //AXI4
    logic AWVALID;
  } write_addr_ch_t;

  write_addr_ch_t WA_CHL;
  logic AWREADY;


  // Write Data Channel
  typedef struct packed {
    logic [ID_WIDTH-1:0] WID;
    logic [DATA_WIDTH-1:0] WDATA;
    logic [NUM_DATA_BYTES-1:0] WSTRB;
    logic WLAST;
    // logic [1-1:0] WUSER; //AXI4
    logic WVALID;
  } write_data_ch_t;

  write_data_ch_t WD_CHL;
  logic WREADY;


  // Write Response Channel
  typedef struct packed {
    logic [ID_WIDTH-1:0] BID;
    logic [1:0] BRESP;
    // logic [1-1:0] BUSER; //AXI4
    logic BVALID;
  } write_response_ch_t;

  write_response_ch_t WR_CHL;
  logic BREADY;


  // Read Address Channel
  typedef struct packed {
    logic [ID_WIDTH-1:0] ARID;
    logic [ADDR_WIDTH-1:0] ARADDR;
    logic [3:0] ARLEN; //Burst_Len = AWLEN +1
    logic [2:0] ARSIZE;
    logic [1:0] ARBURST;
    logic [1:0] ARLOCK;
    logic [3:0] ARCACHE;
    logic [2:0] ARPROT;
    // logic [1-1:0] ARQOS; //AXI4
    // logic [1-1:0] ARREGION; //AXI4
    // logic [1-1:0] ARUSER; //AXI4
    logic ARVALID;
  } read_addr_ch_t;

  read_addr_ch_t RA_CHL;
  logic ARREADY;


  // Read Data Channel
  typedef struct packed {
    logic [ID_WIDTH-1:0] RID;
    logic [DATA_WIDTH-1:0] RDATA;
    logic [1:0] RRESP;
    logic RLAST;
    // logic [1-1:0] RUSER; //AXI4
    logic RVALID;
  } read_data_ch_t;

  read_data_ch_t RD_CHL;
  logic RREADY;


  // Request side: a master, or the interconnect's slave-facing port.
  modport master (
    input  ACLK,
    input  ARESETn,

    // Write Address Channel
    output WA_CHL,
    input  AWREADY,
    // Write Data Channel
    output WD_CHL,
    input  WREADY,
    // Write Response Channel
    input  WR_CHL,
    output BREADY,
    // Read Address Channel
    output RA_CHL,
    input  ARREADY,
    // Read Data Channel
    input  RD_CHL,
    output RREADY
  );

  // Response side: a slave, or the interconnect's master-facing port.
  modport slave (
    input  ACLK,
    input  ARESETn,

    // Write Address Channel
    input  WA_CHL,
    output AWREADY,
    // Write Data Channel
    input  WD_CHL,
    output WREADY,
    // Write Response Channel
    output WR_CHL,
    input  BREADY,
    // Read Address Channel
    input  RA_CHL,
    output ARREADY,
    // Read Data Channel
    output RD_CHL,
    input  RREADY
  );

  // Passive observer for testbenches and assertions: everything is an input.
  modport monitor (
    input ACLK,
    input ARESETn,

    // Write Address Channel
    input WA_CHL,
    input AWREADY,
    // Write Data Channel
    input WD_CHL,
    input WREADY,
    // Write Response Channel
    input WR_CHL,
    input BREADY,
    // Read Address Channel
    input RA_CHL,
    input ARREADY,
    // Read Data Channel
    input RD_CHL,
    input RREADY
  );

endinterface
