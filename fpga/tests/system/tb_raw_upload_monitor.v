`timescale 1ns/1ps
module tb_raw_upload_monitor;
    reg clk=0,rst=0,flag_a=0,pv=0,pr=0,av=0,ar=0;
    reg [1:0] rv=0,rr=0,lost=0;
    reg [63:0] tick=0;
    reg [31:0] tx=32'hfffffffc,stall=100;
    wire [511:0] snap;
    wire [127:0] waits;
    wire [31:0] p0,p1;
    always #5 clk=~clk;
    always @(posedge clk)if(rst)begin
        tick<=tick+1;tx<=tx+1;stall<=stall+2;
    end
    raw_upload_monitor #(.BIN_BITS(3)) dut(.sys_clk(clk),.rst_sys_n(rst),.timestamp_now(tick),
        .raw_valid(rv),.raw_ready(rr),.cycle_drop_lsb(lost),.cycle0(tick[31:0]),.cycle1(32'd103),
        .level0(32'd80000),.level1(32'd79999),.arb_valid(av),.arb_ready(ar),.packet_valid(pv),.packet_ready(pr),
        .flag_a(flag_a),.tx_level(12'd2048),.tx_words(tx),.gpif_stalls(stall),.snapshot(snap),
        .peak0(p0),.peak1(p1),.wait_counts(waits));
    initial begin
        repeat(3)@(negedge clk);rst=1;
        rv=3;rr=1;av=1;ar=1;@(negedge clk);
        rr=0;@(negedge clk);
        ar=0;pv=1;pr=1;@(negedge clk);
        pr=0;repeat(2)@(negedge clk);flag_a=1;@(negedge clk);
        lost=3;rv=0;@(negedge clk);
        if(snap[255:0]!=={32'd79999,32'd80000,32'd103,32'd5,32'h08000007,64'd5,32'd1})$fatal(1,"snapshot metadata");
        if(snap[511:256]!=={32'd12,32'd6,32'd1,32'd2,32'd1,32'd1,32'd1,32'd6})$fatal(1,"snapshot split or wrap");
        repeat(17)@(negedge clk);
        if(snap[31:0]!==1 || waits!=={32'd1,32'd2,32'd1,32'd1} || p0!==80000 || p1!==79999)$fatal(1,"sticky counts");
        lost=2;@(negedge clk);
        if(snap[31:0]!==2 || snap[97:96]!==1 || snap[287:256]!==9 || snap[511:480]!==18 || snap[447:288]!==0)$fatal(1,"rolling window");
        rst=0;@(negedge clk);if(snap!==0 || waits!==0 || p0!==0 || p1!==0)$fatal(1,"reset");
        $display("tb_raw_upload_monitor_PASS split wrap rolling simultaneous");$finish;
    end
endmodule
