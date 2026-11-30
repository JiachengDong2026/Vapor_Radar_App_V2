`timescale 1ns/1ps
`default_nettype none
module tb_wms_rational_retune;
    reg clk=0,rst=0;
    always #5 clk=~clk;
    wire cv,cw,cr,ce,valid;
    wire [31:0] ca,cd,rd,phase,cycle;
    wire [3:0] cs;
    cfg_test_bfm bus(.clk(clk),.rst_n(rst),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(cs),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce));
    wms_wavegen dut(.sys_clk(clk),.rst_sys_n(rst),.enable(1'b1),.timestamp_now(64'd0),.time_sync_valid(1'b1),
        .transport_ready(1'b1),.max_update_hz(32'd20000000),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(cs),
        .cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce),.dac_sample_valid(valid),.dac_sample_ready(1'b1),.cycle_id(cycle),.sine_phase(phase));
    localparam [127:0] D = 128'd100000000000;
    localparam [127:0] A = (128'd53789123 * 137) << 32;
    localparam [127:0] B = (128'd1234567 * 137) << 32;
    localparam [127:0] C = (128'd29999984 * 200) << 32;
    reg [127:0] n, sine_num, saw_num, saw_word, sine_word;
    reg [31:0] saved_cycle;
    integer j, last_sample;
    reg count_old=0;
    always @(posedge clk) if(count_old && valid)last_sample=last_sample+1;
    task next_sample;
        begin @(negedge clk);while(!valid)@(negedge clk);end
    endtask
    initial begin
        repeat(5)@(negedge clk);rst=1;
        bus.write32('h2010,1234567);bus.write32('h201c,53789123);
        bus.write32('h2028,730000);bus.write32('h2040,1);bus.write32('h2004,4);
        repeat(4)@(negedge clk);bus.write32('h2004,1);next_sample;
        // Jump to a known state after over one day; no simulated wall-time claim.
        n=128'd63065708867;
        sine_num=n*A+D/2;saw_num=n*B;sine_word=sine_num/D;saw_word=saw_num/D;
        dut.sin_acc=sine_word[31:0];dut.sine_residue=sine_num%D;
        dut.saw_phase=saw_word[31:0];dut.saw_residue=saw_num%D;dut.cycle_id=1+saw_word[63:32];
        for(j=0;j<4096;j=j+1)begin
            next_sample;n=n+1;sine_word=(n*A+D/2)/D;saw_word=n*B/D;
            if(phase!==sine_word[31:0] || dut.saw_phase!==saw_word[31:0] || cycle!==1+saw_word[63:32])
                $fatal(1,"long horizon state divergence index=%d",n);
        end
        // Count emitted old samples through the wrap-boundary commit; mode 1
        // preserves the full fractional phase when changing both f and P.
        count_old=1;last_sample=-1;
        bus.write32('h201c,29999984);bus.write32('h2028,500000);bus.write32('h2004,5);
        @(posedge dut.config_changed);@(negedge clk);count_old=0;
        sine_num=(n+last_sample)*A+D/2;
        for(j=0;j<4096;j=j+1)begin
            next_sample;sine_word=(sine_num+j*C)/D;
            if(phase!==sine_word[31:0])$fatal(1,"phase-preserving retune j=%d got=%h expected=%h",j,phase,sine_word[31:0]);
        end
        bus.write32('h2040,2);bus.write32('h2004,5);@(posedge dut.config_changed);
        for(j=0;j<200;j=j+1)begin
            next_sample;sine_word=(j*C+D/2)/D;
            if(phase!==sine_word[31:0])$fatal(1,"phase-reset retune j=%d",j);
        end
        $display("TEST_PASS tb_wms_rational_retune 24h jump-ahead, live frequency/rate commit, phase reset");$finish;
    end
    initial begin #22000000;$fatal(1,"timeout");end
endmodule
`default_nettype wire
