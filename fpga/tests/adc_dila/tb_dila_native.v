`timescale 1ns/1ps
// Drive a permanently backlogged input. With LPF bypass, phase 0 and a 1/8-turn
// H2 correction, the rounded I/Q and both integer magnitudes are known exactly.
module tb_dila_native;
    reg clk=0,rst_n=0,cv=0,sv=0,scan=0,drain=0;
    always #5 clk=~clk;
    reg [31:0] addr=0,data=0,sample=0,cycle=0;
    reg [63:0] tick=0;
    wire sr,ce,mv,sof,last;
    wire [31:0] md,mc,mf;
    wire [63:0] mt;
    wire ready=drain && tick[2:0]>2;
    wire [63:0] start_tick=cycle*64'd2000000;
    dila_core #(.NATIVE_SUPPORTED(1),.MAX_POINTS(20480),.USE_CAPTURE_TAGS(1)) dut(
        .sys_clk(clk),.rst_sys_n(rst_n),.sample_valid(sv),.sample_ready(sr),.sample_data(sample),.sample_flags(8'd0),
        .wms_scan_start(scan),.wms_cycle_id(cycle),.wms_sine_phase(32'd0),.wms_phase_valid(1'b1),
        .timestamp_now(tick),.time_sync_valid(1'b1),.capture_tag({2'b11,start_tick,tick,32'd0,cycle}),
        .input_sample_rate_hz(32'd1000000),.expected_per_cycle(32'd0),.input_overflow_pulse(1'b0),
        .cfg_valid(cv),.cfg_write(cv),.cfg_addr(addr),.cfg_wdata(data),.cfg_wstrb(4'hf),.cfg_error(ce),
        .m_valid(mv),.m_ready(ready),.m_data(md),.m_sof(sof),.m_last(last),.m_cycle_id(mc),.m_timestamp(mt),.m_flags(mf));
    task write_reg;
        input [31:0] a,d;input bad;
        begin
            @(negedge clk);cv=1;addr=a;data=d;@(posedge clk);
            if(ce!==bad)$fatal(1,"write %h=%d error=%d",a,d,ce);
            @(negedge clk);cv=0;
        end
    endtask
    integer want=1,word_no=0,first=0,total,count,idx,q,expected,received=0,n;
    function integer length;
        input integer c;
        begin length=c==1?10000:c==2?20000:20480;end
    endfunction
    always @(posedge clk)begin
        tick<=tick+1;
        if(mv && ready)begin
            total=length(want);count=total-first<256?total-first:256;
            if(mc!==want || mt!==want*64'd2000000 || (mf&'h28)!==(want==4?'h28:0))$fatal(1,"native cycle/flags %d %h",mc,mf);
            case(word_no)
                0:expected=2;1:expected=1000000;2:expected=total;3:expected=(((total+255)/256)<<16)|(first/256);
                4:expected=first;5:expected=count;6:expected=8;7:expected=0;
                default:begin
                    idx=first+(word_no-8)/2;
                    q=$rtoi((131072.0+idx)*92681.0/131072.0+0.5);
                    expected=word_no%2 ? $rtoi($sqrt(2.0*q*q)) : 131071+idx;
                    if(word_no%2)received=received+1;
                end
            endcase
            if(md!==expected || sof!==(word_no==0) || last!==(word_no==7+2*count))
                $fatal(1,"cycle %d first %d word %d got %d expected %d",mc,first,word_no,md,expected);
            if(last)begin
                word_no=0;first=first+count;
                if(first==total)begin first=0;want=want+1;end
            end else word_no=word_no+1;
        end
    end
    initial begin
        repeat(6)@(negedge clk);rst_n=1;
        write_reg('h501c,0,0);write_reg('h5040,127,0);write_reg('h5004,4,1);
        write_reg('h500c,'hffffffff,0);write_reg('h5040,256,0);
        write_reg('h5018,'h20000000,0);write_reg('h5020,7,0);write_reg('h5004,4,0);
        repeat(120)@(negedge clk);
        if(dut.decimation!==1 || dut.rate_actual!==1000000)$fatal(1,"native commit");
        write_reg('h5004,1,0);
        for(cycle=1;cycle<=4;cycle=cycle+1)begin
            scan=1;@(negedge clk);scan=0;
            for(n=0;n<length(cycle)+(cycle==4);n=n+1)begin
                sample=131072+n;sv=1;
                @(posedge clk);while(!sr)@(posedge clk);
                @(negedge clk);sv=0;
            end
            // Hold two complete scans in the word FIFO, then randomly stall its consumer.
            if(cycle==3)drain=1;
        end
        scan=1;@(negedge clk);scan=0;
        wait(want==5);repeat(10)@(negedge clk);
        if(received!=70960 || dut.out_count!==70961 || dut.frame_drops!==1 || dut.error_status!==4)$fatal(1,"native loss counters");
        $display("DLIA_NATIVE_PASS checked=%d overflow=1",received);$finish;
    end
    initial begin #30000000;$fatal(1,"native timeout");end
endmodule
