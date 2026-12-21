`timescale 1ns/1ps
// Observe the decimated IQ bus before framing; no fabricated trailing scan.
module tb_adc_replay;
    reg clk=0, rst_n=0, valid=0, scan=0, write=0;
    always #5 clk=~clk;
    reg [31:0] addr, data, cycle, phase, sample;
    reg [63:0] base_tick, tick;
    wire ready, cfg_ready, cfg_error;
    integer src, dst, points, n, outputs=0;
    dila_core #(.USE_CAPTURE_TAGS(1),.OUTPUT_FORMAT(1)) dut(
        .sys_clk(clk),.rst_sys_n(rst_n),.sample_valid(valid),.sample_ready(ready),.sample_data(sample),
        .sample_flags({7'd0,sample==32'h007fffff || sample==32'hff800000}),
        .wms_scan_start(scan),.wms_cycle_id(cycle),.wms_sine_phase(phase),.wms_phase_valid(1'b1),
        .timestamp_now(tick),.time_sync_valid(1'b0),.capture_tag({2'b01,base_tick,tick,phase,cycle}),
        .input_sample_rate_hz(32'd1000000),.expected_per_cycle(points),.input_overflow_pulse(1'b0),
        .cfg_valid(write),.cfg_write(write),.cfg_addr(addr),.cfg_wdata(data),.cfg_wstrb(4'hf),
        .cfg_ready(cfg_ready),.cfg_error(cfg_error),.m_ready(1'b1));

    task configure;
        input [31:0] a,d;
        begin
            @(negedge clk); addr=a; data=d; write=1;
            @(posedge clk); if(!cfg_ready || cfg_error) $fatal(1,"DLIA configuration failed");
            @(negedge clk); write=0;
        end
    endtask
    always @(posedge clk) if(rst_n && dut.point_valid) begin
        if(dut.point_tag[31:0]!==cycle || dut.point_tag[127:64]!==base_tick+outputs*10000+9900)
            $fatal(1,"Unexpected output tag at point %0d",outputs);
        $fdisplay(dst,"%0d,%0d,%0d,%0d,%0d,%0d",cycle,outputs*100+99,
            $signed(dut.point_data[31:0]),$signed(dut.point_data[63:32]),
            $signed(dut.point_data[95:64]),$signed(dut.point_data[127:96]));
        outputs=outputs+1;
    end
    initial begin
        src=$fopen("adc.txt","r"); dst=$fopen("../iq.csv","w");
        if(!src || !dst) $fatal(1,"Replay file open failed");
        if($fscanf(src,"%d %d %d",points,cycle,base_tick)!=3) $fatal(1,"Missing replay header");
        $fdisplay(dst,"cycle,sample_index,i1,q1,i2,q2");
        tick=base_tick;
        repeat(8) @(negedge clk); rst_n=1;
        configure(32'h5020,1); // tagged reference, IQ output, filtering enabled
        configure(32'h5004,4); repeat(100) @(negedge clk); configure(32'h5004,1);
        @(negedge clk); scan=1; @(negedge clk); scan=0;
        for(n=0;n<points;n=n+1) begin
            if($fscanf(src,"%d %h",sample,phase)!=2) $fatal(1,"Missing sample %0d",n);
            valid=1; @(posedge clk); if(!dut.sample_fire) $fatal(1,"Dropped ADC sample %0d",n);
            @(negedge clk); valid=0; repeat(99) @(negedge clk); tick=tick+100;
        end
        repeat(100) @(negedge clk);
        $fclose(src); $fclose(dst);
        if(outputs!=points/100 || dut.error_status!=0) $fatal(1,"outputs=%0d errors=%h",outputs,dut.error_status);
        $display("REPLAY_PASS cycle=%0d samples=%0d IQ=%0d",cycle,points,outputs); $finish;
    end
endmodule
