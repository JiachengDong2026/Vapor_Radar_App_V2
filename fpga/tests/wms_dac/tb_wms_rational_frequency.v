`timescale 1ns/1ps
`default_nettype none
module tb_wms_rational_frequency;
    reg clk=0,rst=0;
    always #5 clk=~clk;
    wire cv,cw,cr,ce,valid;
    wire [31:0] ca,cd,rd,phase,cycle;
    wire [3:0] cs;
    cfg_test_bfm bus(.clk(clk),.rst_n(rst),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(cs),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce));
    wms_wavegen dut(.sys_clk(clk),.rst_sys_n(rst),.enable(1'b1),.timestamp_now(64'd0),.time_sync_valid(1'b1),
        .transport_ready(1'b1),.max_update_hz(32'd20000000),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(cs),
        .cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce),.dac_sample_valid(valid),.dac_sample_ready(1'b1),.cycle_id(cycle),.sine_phase(phase));
    localparam [95:0] D=96'd100000000000;
    task check_setting;
        input integer saw_mhz,sine_mhz,rate,count;
        integer n,p;
        reg [95:0] sine_num,saw_num,turns;
        reg [31:0] expected;
        begin
            bus.write32('h2004,2);bus.write32('h2010,saw_mhz);bus.write32('h201c,sine_mhz);
            bus.write32('h2028,rate);bus.write32('h2040,2);bus.write32('h2024,'h13579bdf);
            bus.write32('h2004,4);repeat(3)@(negedge clk);bus.write32('h2004,1);
            p=(100000000+rate-1)/rate;
            for(n=0;n<count;n=n+1)begin
                @(negedge clk);while(!valid)@(negedge clk);
                sine_num=((96'd1*n*sine_mhz*p)<<32)+(D>>1);
                saw_num=(96'd1*n*saw_mhz*p)<<32;
                expected=sine_num/D+32'h13579bdf;turns=saw_num/D;
                if(phase!==expected || dut.saw_phase!==turns[31:0] || cycle!==1+turns[63:32])
                    $fatal(1,"freq=%d rate=%d n=%d phase=%h expected=%h cycle=%d",sine_mhz,rate,n,phase,expected,cycle);
            end
            $display("checked saw_mHz=%0d sine_mHz=%0d update_Hz=%0d samples=%0d",saw_mhz,sine_mhz,rate,count);
        end
    endtask
    initial begin
        repeat(5)@(negedge clk);rst=1;
        check_setting(100000,30000000,500000,15001);
        check_setting(100000,20000000,500000,5001);
        check_setting(100000,29999984,500000,10003);
        check_setting(123457,53789123,730000,12001);
        check_setting(1,1,20000000,16384); // sub-LSB increments, minimum working pipeline period
        check_setting(999983,0,500000,1003);
        check_setting(123457,250000000,500000,1003); // exactly at Nyquist
        check_setting(553001,249999999,500000,2003);
        $display("TEST_PASS tb_wms_rational_frequency");$finish;
    end
    initial begin #110000000;$fatal(1,"timeout");end
endmodule
`default_nettype wire
