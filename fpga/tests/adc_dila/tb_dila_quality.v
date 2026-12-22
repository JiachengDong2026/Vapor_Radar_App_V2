`timescale 1ns/1ps
module tb_dila_quality;
    reg clk=0,rst=0,sv=0,cv=0,cw=0;
    reg [7:0] flags=0;
    reg [193:0] tag=0;
    reg [31:0] ca=0,cd=0;
    wire [1:0] ready;
    reg [31:0] cycle=0,live_id=0;
    reg live_valid=0,scan=0;
    integer n;
    always #5 clk=~clk;
    genvar i;
    generate for(i=0;i<2;i=i+1)begin:cores
        wire valid,sof;
        wire [31:0] frame_cycle,frame_flags;
        reg [4:0] seen=0;
        always @(posedge clk)if(valid && sof)begin
            if(frame_cycle<2 || frame_cycle>6 || frame_flags[4] !== (frame_cycle!=6) ||
               frame_flags[5] !== (frame_cycle==5))
                $fatal(1,"DLIA%0d unexpected cycle %0d flags %h",i,frame_cycle,frame_flags);
            seen[frame_cycle-2]<=1;
        end
        dila_core #(.USE_CAPTURE_TAGS(1),.BASE_ADDR(32'h5000+i*256)) dut(
            .sys_clk(clk),.rst_sys_n(rst),.sample_valid(sv),.sample_ready(ready[i]),
            .sample_data(32'd100),.sample_flags(flags),.capture_tag(tag),
            .wms_scan_start(scan),.wms_cycle_id(live_id),.wms_sine_phase(32'd0),.wms_phase_valid(live_valid),
            .timestamp_now(64'd1),.time_sync_valid(1'b1),.input_sample_rate_hz(32'd1000000),
            .expected_per_cycle(32'd0),.input_overflow_pulse(1'b0),
            .cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(4'hf),
            .cfg_ready(),.cfg_rdata(),.cfg_error(),.cfg_error_code(),
            .m_ready(1'b1),.m_valid(valid),.m_data(),.m_keep(),.m_sof(sof),.m_last(),.m_source_id(),.m_msg_id(),
            .m_timestamp(),.m_cycle_id(frame_cycle),.m_flags(frame_flags),.output_queue_level(),.datapath_idle());
    end endgenerate
    task wr;
        input [31:0] a,d;
        begin @(negedge clk);cv=1;cw=1;ca=a;cd=d;@(negedge clk);cv=0;cw=0;end
    endtask
    task sample;
        input phase;input [7:0] f;
        begin
            @(negedge clk);tag={1'b1,phase,64'd0,64'd1,32'd0,cycle};flags=f;sv=1;
            wait(ready==3);@(posedge clk);@(negedge clk);sv=0;
            repeat(8)@(negedge clk);
        end
    endtask
    initial begin
        repeat(5)@(negedge clk);rst=1;wr('h5004,1);wr('h5104,1);
        // CNV precedes the first WMS tick. The old tag can arrive after that tick.
        sample(0,0);live_id=1;live_valid=1;sample(0,0);
        if(cores[0].dut.error_status[7] || cores[1].dut.error_status[7] ||
           cores[0].dut.input_count!=0 || cores[1].dut.input_count!=0)
            $fatal(1,"pre-scan samples entered DLIA quality or input counts");
        // A bad tag belonging to the new scan is still a real error, even as its first sample.
        cycle=1;sample(0,0);
        if(!cores[0].dut.error_status[7] || !cores[1].dut.error_status[7] ||
           !cores[0].dut.cycle_partial || cores[0].dut.out_count!=0 || cores[1].dut.out_count!=0)
            $fatal(1,"invalid captured phase must fail despite live valid phase");
        cycle=2;
        for(n=0;n<100;n=n+1)sample(1,0);
        if(cores[0].dut.cycle_partial || cores[1].dut.cycle_partial)$fatal(1,"valid cycle retained partial");
        wr('h500c,128);wr('h510c,128);
        if(cores[0].dut.error_status[7] || cores[1].dut.error_status[7])$fatal(1,"quality error clear failed");
        cycle=3;
        sample(1,1);
        if(!cores[0].dut.error_status[7] || !cores[1].dut.error_status[7] ||
           cores[0].dut.in_sat_count!=1 || cores[1].dut.in_sat_count!=1 ||
           cores[0].dut.cycle_partial || cores[1].dut.cycle_partial)
            $fatal(1,"saturation diagnostic or completeness incorrect");
        for(n=1;n<100;n=n+1)sample(1,0);
        for(cycle=4;cycle<=5;cycle=cycle+1)begin
            live_id=cycle;scan=1;@(negedge clk);scan=0;
            for(n=0;n<100;n=n+1)sample(1,0);
        end
        wait(cores[0].seen==7 && cores[1].seen==7);
        // Restart without a soft reset: the stale cycle ID need not be zero.
        cycle=5;live_valid=0;wr('h5004,0);wr('h5104,0);
        wait(cores[0].seen==15 && cores[1].seen==15);
        repeat(32)@(negedge clk);
        wr('h500c,128);wr('h510c,128);wr('h5004,1);wr('h5104,1);
        live_id=6;live_valid=1;sample(0,0);
        if(cores[0].dut.error_status[7] || cores[1].dut.error_status[7])
            $fatal(1,"restart misclassified old tag");
        cycle=6;
        for(n=0;n<100;n=n+1)sample(1,0);
        if(cores[0].dut.input_count!=100 || cores[1].dut.input_count!=100)
            $fatal(1,"restart lost valid samples");
        cycle=7;live_id=7;scan=1;@(negedge clk);scan=0;
        wait(cores[0].seen==31 && cores[1].seen==31);
        sample(1,0);sample(0,0);
        if(!cores[0].dut.error_status[7] || !cores[1].dut.error_status[7] ||
           !cores[0].dut.cycle_partial || !cores[1].dut.cycle_partial)
            $fatal(1,"mid-scan phase fault suppressed");
        $display("TEST_PASS tb_dila_quality both channels invalid capture phase startup, valid phase, saturation");$finish;
    end
    initial begin #100000;$fatal(1,"watchdog");end
endmodule
