# Module Interface Specifications

Status: Draft

## axi_interconnect_top
Integrates read, write, and shared control logic.

## axi_read_path
Handles AR request routing and R response routing.

## axi_write_path
Handles AW, W, and B channels.

## axi_addr_decoder
Determines destination slave from address.

## axi_arbiter
Selects between competing master requests.

## axi_master_tracker
Tracks outstanding transactions for each master.

## TODO
- Define exact ports and widths
- Define transaction accept/complete signals
- Define arbitration ownership interfaces
- Define SystemVerilog package and naming conventions