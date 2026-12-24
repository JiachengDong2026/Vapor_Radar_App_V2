`timescale 1ns/1ps
`include "register_map.vh"
// Fixed-clock converter for the top bin. The SYS serializer stays idle high
// (CS) / low (SCK,CNV) throughout the four-phase run/drain handshake.
module adc_ad4630_fast(
    input wire sys_clk,adc_fast_clk,rst_sys_n,run,
    input wire [4:0] cnv_ticks,input wire [19:0] busy_timeout,
    input wire [7:0] adc_sdo,input wire adc_busy,
    output reg cnv,cs_n,sck,output wire draining,launch,
    output reg valid,failed,output reg [47:0] words
);
    reg request,stopping,active;
    (* ASYNC_REG="TRUE" *) reg [2:0] release_pipe,run_sync;
    (* ASYNC_REG="TRUE" *) reg [1:0] active_sync,launch_sync,result_sync;
    (* ASYNC_REG="TRUE" *) reg busy_meta,busy_sync;
    reg launch_toggle,result_toggle,launch_seen,result_seen;
    reg [48:0] result;
    assign draining=request || stopping || active_sync[1];
    assign launch=launch_sync[1]!=launch_seen;
    // Hold request until acknowledged even if STOP immediately follows START.
    // Never accept new settings until the last result and quiet time drain.
    always @(posedge sys_clk or negedge rst_sys_n)begin
        if(!rst_sys_n)begin
            request<=0;stopping<=0;active_sync<=0;
            launch_sync<=0;launch_seen<=0;result_sync<=0;result_seen<=0;
            valid<=0;failed<=0;words<=0;
        end else begin
            active_sync<={active_sync[0],active};
            if(!draining && run)request<=1;
            if(request && !run)stopping<=1;
            if(active_sync[1] && (stopping || !run))request<=0;
            if(!request && !active_sync[1])stopping<=0;
            launch_sync<={launch_sync[0],launch_toggle};launch_seen<=launch_sync[1];
            result_sync<={result_sync[0],result_toggle};result_seen<=result_sync[1];
            valid<=0;failed<=0;
            // Bundled data held for >= 40 ADC clocks, path bounded to 6 ns.
            if(result_sync[1]!=result_seen)begin
                words<=result[47:0];valid<=!result[48];failed<=result[48];
            end
        end
    end
    // Dedicated reset source for asynchronous assertion and synchronous release.
    reg fast_reset_n;
    always @(posedge sys_clk or negedge rst_sys_n)
        if(!rst_sys_n)fast_reset_n<=0;else fast_reset_n<=1;
    always @(posedge adc_fast_clk or negedge fast_reset_n)
        if(!fast_reset_n)release_pipe<=0;else release_pipe<={release_pipe[1:0],1'b1};
    wire rst_n=release_pipe[2];
    reg [4:0] width_latched;
    reg [19:0] timeout_latched,age;
    reg [5:0] remaining;
    reg [1:0] quiet;
    reg [2:0] state,nibble;
    reg [23:0] fast_shift0,fast_shift1;
    reg seen_busy;
    always @(posedge adc_fast_clk or negedge rst_n)begin
        if(!rst_n)begin
            run_sync<=0;busy_meta<=0;busy_sync<=0;active<=0;
            width_latched<=2;timeout_latched<=100;
            launch_toggle<=0;result_toggle<=0;result<=0;
            state<=0;remaining<=0;quiet<=0;cnv<=0;cs_n<=1;sck<=0;
            age<=0;seen_busy<=0;nibble<=0;fast_shift0<=0;fast_shift1<=0;
        end else begin
            run_sync<={run_sync[1:0],request};busy_meta<=adc_busy;busy_sync<=busy_meta;
            if(remaining!=0)remaining<=remaining-1'b1;
            if(quiet!=0)quiet<=quiet-1'b1;
            case(state)
                0:if(remaining==0 && quiet==0)begin
                    if(!active && run_sync[2])begin
                        // Configuration held from before request through drain.
                        width_latched<=cnv_ticks;timeout_latched<=busy_timeout;active<=1;
                    end else if(!run_sync[2])active<=0;
                    else begin
                        cnv<=1;launch_toggle<=!launch_toggle;remaining<=`ADC_DUAL_LIMIT_PERIOD-1;
                        age<=0;seen_busy<=0;state<=1;
                    end
                end
                1:begin
                    age<=age+1'b1;
                    if(age+1>=width_latched)cnv<=0;
                    if(busy_sync)seen_busy<=1;
                    if(seen_busy && !busy_sync && age>=30)begin
                        cs_n<=0;nibble<=0;state<=2;
                    end else if(age>=timeout_latched)begin
                        result<={1'b1,48'd0};result_toggle<=!result_toggle;quiet<=3;state<=0;
                    end
                end
                2:state<=3;
                3:begin sck<=1;state<=4;end
                4:begin
                    sck<=0;
                    fast_shift0<={fast_shift0[19:0],adc_sdo[0],adc_sdo[1],adc_sdo[2],adc_sdo[3]};
                    fast_shift1<={fast_shift1[19:0],adc_sdo[4],adc_sdo[5],adc_sdo[6],adc_sdo[7]};
                    if(nibble==5)state<=5;else begin nibble<=nibble+1'b1;state<=3;end
                end
                5:begin
                    cs_n<=1;result<={1'b0,fast_shift1,fast_shift0};result_toggle<=!result_toggle;
                    quiet<=2;state<=0;
                end
                default:state<=0;
            endcase
        end
    end
endmodule
