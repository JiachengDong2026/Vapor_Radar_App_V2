`timescale 1ns/1ps
module tb_adc_ad4630_fast;
    reg sys=0,reset_n=0,run=0,busy=0;
    always #5 sys=!sys;
    wire clk,cnv,cs_n,sck,draining,launch,valid,failed;
    wire [47:0] words;
    clk_rst_mgr #(.SIMULATION(1)) clocks(.ref_clk(sys),.ext_reset_n(reset_n),.sw_global_reset(1'b0),.adc_fast_clk(clk));
    adc_ad4630_fast dut(.sys_clk(sys),.adc_fast_clk(clk),.rst_sys_n(reset_n),.run(run),
        .cnv_ticks(5'd2),.busy_timeout(20'd45),.adc_busy(busy),.adc_sdo(8'h55),
        .cnv(cnv),.cs_n(cs_n),.sck(sck),.draining(draining),.launch(launch),
        .valid(valid),.failed(failed),.words(words));
    integer starts=0,tags=0,good=0,errors=0,mode=0;
    realtime last=0,quiet=0;
    always @(posedge cs_n)quiet=$realtime;
    always @(posedge cnv)begin
        if(last!=0 && ($realtime-last<500.650 || $realtime-quiet<29.99))$fatal(1,"short CNV or quiet time");
        starts=starts+1;last=$realtime;
        if(mode!=2)begin busy=1;#(mode==1?390:265);busy=0;end
    end
    always @(posedge sys)if(reset_n)begin
        if(launch)tags=tags+1;
        if(valid)begin
            if(words!==48'haaaaaaaaaaaa)$fatal(1,"bad payload");
            good=good+1;
        end
        if(failed)errors=errors+1;
    end
    task stop_check;
        begin
            @(negedge sys);run=0;wait(!draining);repeat(5)@(negedge sys);
            if(starts!=tags || tags!=good+errors || !cs_n || cnv || sck)$fatal(1,"drain");
        end
    endtask
    initial begin
        repeat(8)@(negedge sys);reset_n=1;
        repeat(5)@(negedge sys);run=1;@(negedge sys);stop_check;
        run=1;wait(good>=10);stop_check;
        mode=1;run=1;wait(good>=15);stop_check;
        if(errors!=0)$fatal(1,"late BUSY");
        mode=2;run=1;wait(errors>=3);stop_check;
        mode=0;run=1;@(negedge cs_n);#2;reset_n=0;run=0;
        repeat(10)@(negedge sys);reset_n=1;repeat(10)@(negedge sys);
        if(draining || valid || failed || launch || cnv || sck || !cs_n)$fatal(1,"reset");
        starts=0;tags=0;good=0;errors=0;run=1;wait(good==5);stop_check;
        $display("ADC_AD4630_FAST_PASS restart late_busy timeout reset drain");$finish;
    end
    initial begin #50000;$fatal(1,"fast PHY watchdog");end
endmodule
