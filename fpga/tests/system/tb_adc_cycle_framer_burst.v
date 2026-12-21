`timescale 1ns/1ps
// 100 MHz SYS, 1 MSPS, 100 Hz scans. Stop the sink, not the ADC.
module tb_adc_cycle_framer_burst;
    reg clk=0,rst=0,v=0,flush=0,drain=0;
    always #5 clk=~clk;
    reg [31:0] cid=0,data=0;
    wire ready,mv,sof,last;
    wire [31:0] md,mc,mf,drops,cdrops,frames,level;
    wire [63:0] mt;
    integer cycle,point,received=0,frag=0,word_index=0,count,expected;
    function [31:0] sample;input integer index;begin
        case (index)
            0:sample=32'hff800000;
            1:sample=32'h007fffff;
            default:sample=index[0] ? -index : index;
        endcase
    end endfunction
    // Hold the very last beat of cycle 0 until cycle 16's first sample.
    wire held=mc==0 && frames==4 && last;
    wire rdy=drain && (!held || (v && cid==16));
    adc_cycle_framer #(.STORAGE_BITS(24)) dut(
        .sys_clk(clk),.rst_sys_n(rst),.enable(1'b1),.flush(flush),.sample_rate_hz(32'd1000000),
        .s_valid(v),.s_ready(ready),.s_data(data),.s_flags(8'd0),.s_capture_cycle_id(cid),
        .s_cycle_timestamp(cid*64'd1000000),.s_capture_phase_valid(1'b1),.s_capture_time_sync_valid(1'b1),
        .m_valid(mv),.m_ready(rdy),.m_data(md),.m_sof(sof),.m_last(last),.m_cycle_id(mc),
        .m_timestamp(mt),.m_flags(mf),.drop_count(drops),.cycle_drop_count(cdrops),
        .frame_count(frames),.buffered_samples(level));
    always @(posedge clk) if(rst)begin
        if(v && !ready)$fatal(1,"ADC backpressured");
        if(mv && rdy)begin
            count=frag==4 ? 1840 : 2040;
            case(word_index)
                0:expected=32'h00180002;
                1:expected=1000000;
                2:expected=10000;
                3,7:expected=0;
                4:expected=(5<<16)|frag;
                5:expected=frag*2040;
                6:expected=count;
                default:expected=sample(received*10000+frag*2040+word_index-8);
            endcase
            if(mc!==received || mt!==received*1000000 || md!==expected || mf!==(received==18 ? 39 : 7) ||
               sof!==(word_index==0) || last!==(word_index==count+7))
                $fatal(1,"burst cycle=%0d frag=%0d word=%0d got=%h expected=%h",mc,frag,word_index,md,expected);
            if(last)begin
                word_index=0;
                if(frag==4)begin frag=0;received=received==16 ? 18 : received+1;end
                else frag=frag+1;
            end else word_index=word_index+1;
        end
    end
    initial begin
        repeat(4)@(negedge clk);rst=1;
        for(cycle=0;cycle<=18;cycle=cycle+1)begin
            for(point=0;point<10000;point=point+1)begin
                cid=cycle;data=sample(cycle*10000+point);v=1;
                @(negedge clk);v=0;
                if(cycle==16 && point==0)begin
                    if(frames!=5 || level!=150001 || drops!=0)$fatal(1,"same-edge reuse");
                    drain=0;
                end
                // No bank at cycle 17 SOF: count it in full, never send a tail.
                if(cycle==17 && point==0)drain=1;
                repeat(99)@(negedge clk);
            end
            if(cycle==2 || cycle==15 || cycle==17)$display("cycle=%0d drops=%0d cycles=%0d level=%0d",cycle,drops,cdrops,level);
            if(cycle==2 && (drops!=0 || level!=30000))$fatal(1,"short stall lost a full scan");
            // 120 ms without service, longer than the observed 109 ms window.
            if(cycle==11)begin
                if(level!=120000 || drops!=0 || cdrops!=0)$fatal(1,"120 ms sink stall");
                drain=1;
            end
            if(cycle==15 && (frames!=4 || level!=160000 || drops!=0))$fatal(1,"bank released before final beat");
        end
        flush=1;wait(frames==90);repeat(4)@(negedge clk);
        if(level!=0 || received!=19 || drops!=10000 || cdrops!=1)$fatal(1,"burst accounting");
        $display("tb_adc_cycle_framer_burst_PASS same_edge_reuse=1 overflow_cycles=%0d samples_dropped=%0d",cdrops,drops);$finish;
    end
    initial begin #200000000;$fatal(1,"burst timeout");end
endmodule
