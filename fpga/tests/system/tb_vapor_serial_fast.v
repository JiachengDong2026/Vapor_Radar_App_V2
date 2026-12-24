`timescale 1ns/1ps
module tb_vapor_serial_fast;
    tb_vapor_ad4630_dual_integration #(.FAST(1),.SERIAL(1)) test();
endmodule
