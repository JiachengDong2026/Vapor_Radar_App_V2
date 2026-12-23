`timescale 1ns/1ps
// Portable DAC simulation only. Vivado must exercise its actual UNISIM primitive.
`ifdef __ICARUS__
`define VAPOR_SIM_ODDRE1
`elsif VERILATOR
`define VAPOR_SIM_ODDRE1
`endif
`ifdef VAPOR_SIM_ODDRE1
module ODDRE1 #(parameter SRVAL=1'b0)(input wire C,D1,D2,SR,output reg Q);
    reg second;
    always @(posedge C or negedge C)begin
        if(C)begin Q<=SR?SRVAL:D1;second<=SR?SRVAL:D2;end
        else Q<=second;
    end
endmodule
`undef VAPOR_SIM_ODDRE1
`endif
