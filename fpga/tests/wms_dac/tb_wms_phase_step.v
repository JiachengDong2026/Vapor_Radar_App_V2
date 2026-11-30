`timescale 1ns/1ps
`default_nettype none
module tb_wms_phase_step;
    reg clk=0;
    always #5 clk=~clk;
    reg [4:0] residue, fraction;
    reg [31:0] increment;
    wire [4:0] next_residue;
    wire [31:0] next_step;
    integer i,j;
    wms_phase_step #(.W(5), .MODULUS(17)) dut(clk,residue,fraction,increment,next_residue,next_step);
    initial begin
        for(i=0;i<17;i=i+1) for(j=0;j<17;j=j+1) begin
            @(negedge clk);residue=i;fraction=j;increment=32'h7ffffffe;
            repeat(2) @(negedge clk);
            if(next_residue!==(i+j)%17 || next_step!==increment+(i+j)/17)
                $fatal(1,"residue=%d fraction=%d",i,j);
        end
        $display("TEST_PASS tb_wms_phase_step exhaustive modulo-17 range");$finish;
    end
endmodule
`default_nettype wire
