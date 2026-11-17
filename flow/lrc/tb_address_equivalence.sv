// Exhaustive check of every mapped byte address and all burst attributes.
// Both functions reject every unmapped start through address_mapped().
module tb_address_equivalence;
  import axi3_pkg::*;
  function automatic logic reference_supported(input m_a_t a);
    logic [32:0] last_byte;
    last_byte = {1'b0,a.addr} + (({29'd0,a.len}+33'd1) << 4) - 33'd1;
    return address_mapped(a.addr) && (a.len <= 4'd1) &&
      (a.size == SIZE_FULL) && (a.burst == BURST_INCR) &&
      (a.addr[3:0] == 4'd0) && !last_byte[32] &&
      (last_byte[31:16] == a.addr[31:16]) &&
      (last_byte[31:12] == a.addr[31:12]);
  endfunction
  m_a_t a;
  longint cases;
  initial begin
    a='0; cases=0;
    for (int addr=0; addr<131072; addr++)
      for (int len=0; len<16; len++)
        for (int size=0; size<8; size++)
          for (int burst=0; burst<4; burst++) begin
            a.addr=32'(addr); a.len=4'(len); a.size=3'(size); a.burst=2'(burst);
            if (address_supported(a) !== reference_supported(a))
              $fatal(1,"Address legality mismatch addr=%h len=%0d size=%0d burst=%0d",a.addr,len,size,burst);
            cases++;
          end
    // Exercise representative unmapped high bits and the 32-bit wrap boundary.
    for (int n=0; n<100000; n++) begin
      a.addr=$urandom | 32'h0002_0000;
      a.len=4'($urandom); a.size=3'($urandom); a.burst=2'($urandom);
      if (address_supported(a) !== reference_supported(a)) $fatal(1,"Unmapped mismatch");
      cases++;
    end
    $display("PASS address equivalence: %0d cases",cases);
    $finish;
  end
endmodule
