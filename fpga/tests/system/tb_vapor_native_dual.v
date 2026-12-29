`timescale 1ns/1ps
module tb_vapor_native_dual;
    tb_vapor_ad4630_dual_integration #(.FAST(1),.SERIAL(1),.NATIVE(1)) test();
endmodule
