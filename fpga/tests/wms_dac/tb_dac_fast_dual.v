`timescale 1ns/1ps
// Compare every accepted WMS sample with the 24 bits decoded at the pads.
module tb_dac_fast_dual #(parameter DDR=0,SERIAL=0);
    reg clk=0,rst=0;
    always #5 clk=~clk;
    wire cv,cw,cr,ce;
    wire [31:0] ca,cd,rd;
    wire [3:0] cs;
    wire [1:0] sclk,sync_n,sdin,reset_n,clr_n,ldac_n,run;
    integer period=SERIAL?100:DDR?113:125,k;
    reg [31:0] data;
    cfg_test_bfm bus(.clk(clk),.rst_n(rst),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),
        .cfg_wstrb(cs),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce));
    wire dac_clk,dac_phase_clk,dac_pad_clk;
    clk_rst_mgr #(.SIMULATION(1)) serial_clocks(.ref_clk(clk),.ext_reset_n(1'b1),
        .sw_global_reset(1'b0),.dac_clk(dac_clk),.dac_phase_clk(dac_phase_clk),.dac_pad_clk(dac_pad_clk));
    wms_dac_dual dut(.dac_clk(dac_clk),.dac_phase_clk(dac_phase_clk),.dac_pad_clk(dac_pad_clk),.sys_clk(clk),.rst_sys_n(rst),.enable(2'b11),.timestamp_now(64'd0),.time_sync_valid(1'b1),
        .cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(cs),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce),
        .wms_running(run),.dac_sclk(sclk),.dac_sync_n(sync_n),.dac_sdin(sdin),.dac_sdo(2'b0),
        .dac_rst_n(reset_n),.dac_clr_n(clr_n),.dac_ldac_n(ldac_n));
    genvar g;
    generate for(g=0;g<2;g=g+1)begin:ch
        wire [31:0] sample=dut.channels[g].channel.sample_data;
        wire [51:0] mapped=(sample^32'h80000000)*20'hfffff+52'd2147483648;
        wire [23:0] frame;
        wire [31:0] frames;
        ad5791_model model(.sclk(sclk[g]),.sync_n(sync_n[g]),.sdin(sdin[g]),.rst_n(reset_n[g]),
            .clr_n(clr_n[g]),.ldac_n(ldac_n[g]),.last_frame(frame),.frame_count(frames));
        integer accepted=0,completed=0;
        reg [19:0] expected[0:3];
        reg [65:0] tags[0:3];
        // XSim UNISIM adds a 100 ps C-to-Q arc; the portable model is ideal.
        realtime prev_tick=0,fall_tick,first_fall,launch_tick;
        integer edges;
        always @(posedge clk)begin
            if(dut.channels[g].channel.sample_valid && dut.channels[g].channel.sample_ready)begin
                if(accepted-completed>=2)$fatal(1,"FRAME_QUEUE_OVERFLOW");
                expected[accepted%4]=mapped[51:32];
                tags[accepted%4]={dut.channels[g].channel.sample_window,dut.channels[g].channel.sample_first,
                    dut.channels[g].channel.scheduled_cycle,dut.channels[g].channel.scheduled_phase};
                accepted=accepted+1;
            end
            if(dut.channels[g].channel.sample_applied)begin
                if({dut.channels[g].channel.tx_window,dut.channels[g].channel.tx_first,
                    dut.channels[g].channel.tx_cycle,dut.channels[g].channel.tx_phase}!==tags[completed%4])$fatal(1,"TAG_ORDER");
                if(frame!=={4'h1,expected[completed%4]} || frames!==completed+9)$fatal(1,"FRAME_ORDER ch=%d n=%d got=%h",g,completed,frame);
                completed=completed+1;
            end
        end
        always @(negedge sync_n[g])begin
            if(period==100 && prev_tick!=0 && $realtime-prev_tick<52.030)$fatal(1,"SYNC_HIGH");
            launch_tick=$realtime;edges=0;
        end
        always @(negedge sclk[g])if(!sync_n[g] && accepted>completed)begin
            if(edges==0)begin
                first_fall=$realtime;
                if(period==100 && (first_fall-launch_tick<8.028 || first_fall-launch_tick>8.132))$fatal(1,"SYNC_SETUP %f",first_fall-launch_tick);
            end
            else if(period==100 && ($realtime-fall_tick<40.649 || $realtime-fall_tick>40.652))$fatal(1,"SPI_PERIOD");
            edges=edges+1;fall_tick=$realtime;
        end
        always @(posedge sync_n[g])if(reset_n[g] && accepted>completed)begin
            if(edges!=24)$fatal(1,"SPI_FALL_COUNT");
            if(period==100 && ($realtime-fall_tick<4.876 || $realtime-fall_tick>4.980))$fatal(1,"SYNC_HOLD %f",$realtime-fall_tick);
            if(prev_tick!=0 && ($realtime-prev_tick<period*10-4.067 || $realtime-prev_tick>period*10+4.067))$fatal(1,"UPDATE_SPACING %f",$realtime-prev_tick);
            if(period==100 && prev_tick!=0 && ($realtime-prev_tick<999.999 || $realtime-prev_tick>1000.001))$fatal(1,"1M_SPACING");
            if(fall_tick-first_fall<(period==100?934.95:period==113?1035:period==125?1150:1380)-0.002)$fatal(1,"SPI_FRAME_TIME %f",fall_tick-first_fall);
            prev_tick=$realtime;
        end
    end endgenerate
    initial begin
        repeat(5)@(negedge clk);rst=1;repeat(1000)@(negedge clk);
        for(k=0;k<2;k=k+1)begin
            bus.write32('h3024+k*256,SERIAL?24600000:DDR?22222223:20000000);bus.write32('h3004+k*256,5);
        end
        repeat(700)@(negedge clk);
        for(k=0;k<2;k=k+1)begin
            bus.read32('h3040+k*256,data);if(data!==(SERIAL?1000000:DDR?884956:800000))$fatal(1,"CAP");
            bus.read32('h3000+k*256,data);if(data[15:0]!==16'h0106)$fatal(1,"DAC_VERSION");
            bus.write32('h2028+k*256,SERIAL?1000001:DDR?884957:800001);bus.expect_error(1,'h2004+k*256,5);
            if(!SERIAL)begin bus.write32('h2028+k*256,1000000);bus.expect_error(1,'h2004+k*256,5);end
            bus.write32('h200c+k*256,'hffffffff);
            bus.write32('h201c+k*256,20000000);bus.write32('h2028+k*256,SERIAL?1000000:DDR?884956:800000);
            bus.write32('h2004+k*256,5);
            bus.read32('h202c+k*256,data);if(data!==(SERIAL?1000000:DDR?884955:800000))$fatal(1,"FAST_RATE");
            bus.read32('h303c+k*256,data);if(data!==(SERIAL?24600000:DDR?22222222:20000000))$fatal(1,"FAST_SPI");
        end
        wait(ch[0].completed>=8001 && ch[1].completed>=8001);
        // Reset WMS during SPI: the in-flight frame must still be completed at full speed.
        for(k=0;k<2;k=k+1)begin
            bus.read32('h200c+k*256,data);if(data!==0)$fatal(1,"WMS_ERROR");
            bus.read32('h2044+k*256,data);if(data!==0)$fatal(1,"OVERRUN");
            @(negedge sync_n[k]);repeat(12)@(negedge clk);bus.write32('h2004+k*256,2);
        end
        repeat(300)@(negedge clk);
        if(run || ch[0].accepted!=ch[0].completed || ch[1].accepted!=ch[1].completed)$fatal(1,"DRAIN");
        period=200;ch[0].prev_tick=0;ch[1].prev_tick=0;
        for(k=0;k<2;k=k+1)begin
            bus.read32('h3028+k*256,data);if(data!==(k==0?ch[0].completed:ch[1].completed))$fatal(1,"COUNT");
            bus.write32('h2028+k*256,500000);bus.write32('h2004+k*256,5);
            bus.read32('h303c+k*256,data);if(data!==16400000)$fatal(1,"LEGACY_SPI");
        end
        repeat(5000)@(negedge clk);
        if(run!==3 || ch[0].completed<8020 || ch[1].completed<8020)$fatal(1,"RESTART");
        $display("TEST_PASS tb_dac_fast_dual 100Hz/20kHz dual DDR=%d then 500k: %d/%d",DDR,ch[0].completed,ch[1].completed);
        $finish;
    end
    initial begin #12000000;$fatal(1,"TIMEOUT");end
endmodule
