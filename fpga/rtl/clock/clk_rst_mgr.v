`timescale 1ns/1ps
`default_nettype none
// Board's 25 MHz AK17 reference -> 100 MHz sys and GPIF. SIMULATION supplies
// already-scaled clocks for fast tests; the production branch uses MMCME4.
module clk_rst_mgr #(
    parameter integer SIMULATION=0,
    parameter integer GPIF_CLK_HZ=100000000,
    parameter integer RELEASE_CYCLES=16
)(
    input wire ref_clk,ext_reset_n,sw_global_reset,
    output wire sys_clk,gpif_clk,rst_sys_n,rst_gpif_n,clocks_locked,
    output wire adc_fast_clk,output wire rst_persistent_n,output wire dac_clk,dac_phase_clk,dac_pad_clk
);
    wire clock_locked, sys_raw,gpif_raw;
    generate if(SIMULATION)begin:g_sim
        // synthesis translate_off
        // 767 cycles every 7680 ns, without cumulative ps rounding.
        reg adc_serial=0;
        integer adc_edge;
        initial forever begin
            for(adc_edge=0;adc_edge<1534;adc_edge=adc_edge+1)
                #((((adc_edge+1)*64'd7680000/1534)-(adc_edge*64'd7680000/1534))*0.001) adc_serial=!adc_serial;
        end
        assign adc_fast_clk=adc_serial;
        reg serial=0;
        integer edge_index;
        initial forever begin
            for(edge_index=0;edge_index<492;edge_index=edge_index+1)
                #((((edge_index+1)*1000000/492)-(edge_index*1000000/492))*0.001) serial=!serial;
        end
        assign dac_clk=serial;
        assign dac_pad_clk=serial;
        // Same rising edge as serial; SYNC releases 1/5 cycle later.
        reg serial_phase=0;
        always @(posedge serial)begin
            serial_phase=1'b1;
            #0.813 serial_phase=1'b0;
        end
        assign dac_phase_clk=serial_phase;
        // synthesis translate_on
        reg [4:0] lock_count;
        always @(posedge ref_clk or negedge ext_reset_n)
            if(!ext_reset_n)lock_count<=0;
            else if(lock_count!=31)lock_count<=lock_count+1'b1;
        assign clock_locked=&lock_count;
        assign sys_clk=ref_clk;
        if(GPIF_CLK_HZ==50000000)begin:g_half
            reg gpif_half;
            always @(posedge ref_clk or negedge ext_reset_n)
                if(!ext_reset_n)gpif_half<=0;
                else gpif_half<=!gpif_half;
            assign gpif_clk=gpif_half;
        end else begin:g_full
            assign gpif_clk=ref_clk;
        end
    end else begin:g_hw
        wire feedback,feedback_buffered,ref150_raw,ref150,ref25_raw,ref25,primary_locked;
        wire serial_fb,serial_fb_buf,serial_raw,phase_raw,pad_raw,serial_locked;
        MMCME4_BASE #(.CLKIN1_PERIOD(40.0),.DIVCLK_DIVIDE(1),
            .CLKFBOUT_MULT_F(48.0),.CLKOUT0_DIVIDE_F(12.0),.CLKOUT1_DIVIDE(1200000000/GPIF_CLK_HZ),.CLKOUT2_DIVIDE(8),.CLKOUT3_DIVIDE(48),
            .STARTUP_WAIT("FALSE")) u_mmcm(
            .CLKIN1(ref_clk),.CLKFBIN(feedback_buffered),.RST(!ext_reset_n),.PWRDWN(1'b0),
            .CLKFBOUT(feedback),.CLKFBOUTB(),.CLKOUT0(sys_raw),.CLKOUT0B(),
            .CLKOUT1(gpif_raw),.CLKOUT1B(),.CLKOUT2(ref150_raw),.CLKOUT2B(),
            .CLKOUT3(ref25_raw),.CLKOUT3B(),.CLKOUT4(),.CLKOUT5(),.CLKOUT6(),.LOCKED(primary_locked));
        BUFG u_ref150(.I(ref150_raw),.O(ref150));
        MMCME4_BASE #(.CLKIN1_PERIOD(6.666667),.DIVCLK_DIVIDE(5),.CLKFBOUT_MULT_F(41.0),
            .CLKOUT0_DIVIDE_F(5.0),.CLKOUT1_DIVIDE(5),.CLKOUT1_DUTY_CYCLE(0.200),.CLKOUT2_DIVIDE(5)) u_serial_mmcm(
            .CLKIN1(ref150),.CLKFBIN(serial_fb_buf),.RST(!primary_locked),.PWRDWN(1'b0),
            .CLKFBOUT(serial_fb),.CLKOUT0(serial_raw),.CLKOUT1(phase_raw),.CLKOUT2(pad_raw),
            .CLKFBOUTB(),.CLKOUT0B(),.CLKOUT1B(),.CLKOUT2B(),.CLKOUT3(),.CLKOUT3B(),
            .CLKOUT4(),.CLKOUT5(),.CLKOUT6(),.LOCKED(serial_locked));
        BUFG u_serial_fb(.I(serial_fb),.O(serial_fb_buf));
        BUFG u_serial(.I(serial_raw),.O(dac_clk));
        BUFG u_serial_pad(.I(pad_raw),.O(dac_pad_clk));
        BUFG u_serial_phase(.I(phase_raw),.O(dac_phase_clk));
        // Buffered 25 MHz replica / 2 gives a 12.5 MHz PFD without driving two
        // different CMTs directly from one input pin.
        BUFG u_ref25(.I(ref25_raw),.O(ref25));
        wire adc_fb,adc_fb_buf,adc_raw,adc_locked;
        MMCME4_BASE #(.CLKIN1_PERIOD(40.0),.DIVCLK_DIVIDE(2),.CLKFBOUT_MULT_F(95.875),
            .CLKOUT0_DIVIDE_F(12.0)) u_adc_mmcm(
            .CLKIN1(ref25),.CLKFBIN(adc_fb_buf),.RST(!primary_locked),.PWRDWN(1'b0),
            .CLKFBOUT(adc_fb),.CLKOUT0(adc_raw),.LOCKED(adc_locked));
        BUFG u_adc_fb(.I(adc_fb),.O(adc_fb_buf));
        BUFG u_adc_fast(.I(adc_raw),.O(adc_fast_clk));
        assign clock_locked=primary_locked && serial_locked && adc_locked;
        BUFG u_feedback(.I(feedback),.O(feedback_buffered));
        BUFG u_sys(.I(sys_raw),.O(sys_clk));
        BUFG u_gpif(.I(gpif_raw),.O(gpif_clk));
    end endgenerate
    wire release_reset=ext_reset_n && clock_locked && !sw_global_reset;
    (* ASYNC_REG="TRUE" *)reg[RELEASE_CYCLES-1:0] sys_release,gpif_release;
    // Diagnostic/time state survives a later MMCM unlock. POR alone clears it.
    // Latch the already synchronized operational release. Raw MMCM LOCKED must
    // never fan into synchronous data/enable logic outside its first capture.
    reg persistent_ready;
    always @(posedge sys_clk or negedge ext_reset_n)
        if(!ext_reset_n)persistent_ready<=0;
        else if(sys_release[RELEASE_CYCLES-1])persistent_ready<=1;
    assign rst_persistent_n=persistent_ready;
    always @(posedge sys_clk or negedge release_reset)
        if(!release_reset)sys_release<=0;
        else sys_release<={sys_release[RELEASE_CYCLES-2:0],1'b1};
    always @(posedge gpif_clk or negedge release_reset)
        if(!release_reset)gpif_release<=0;
        else gpif_release<={gpif_release[RELEASE_CYCLES-2:0],1'b1};
    assign clocks_locked=clock_locked;
    assign rst_sys_n=sys_release[RELEASE_CYCLES-1];
    assign rst_gpif_n=gpif_release[RELEASE_CYCLES-1];
endmodule
`default_nettype wire
