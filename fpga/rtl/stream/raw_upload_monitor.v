`default_nettype none
// All inputs are in SYS, including the existing synchronized FLAG A and
// Gray-decoded GPIF counters. No control path from this monitor to the stream.
module raw_upload_monitor #(parameter integer BIN_BITS=23)(
    input wire sys_clk,rst_sys_n,
    input wire [63:0] timestamp_now,
    input wire [1:0] raw_valid,raw_ready,cycle_drop_lsb,
    input wire [31:0] cycle0,cycle1,level0,level1,
    input wire arb_valid,arb_ready,packet_valid,packet_ready,flag_a,
    input wire [11:0] tx_level,
    input wire [31:0] tx_words,gpif_stalls,
    output reg [511:0] snapshot,
    output reg [31:0] peak0,peak1,
    output wire [127:0] wait_counts
);
    // A valid RAW head is either accepted, competing for CAPTURE, waiting
    // for SEND, or blocked by the transport. Residual ticks include idle.
    wire pending=|raw_valid;
    wire full=pending && packet_valid && !packet_ready;
    wire [4:0] events={full && flag_a,full && !flag_a,
        pending && packet_valid && packet_ready,
        pending && arb_valid && arb_ready && !(|raw_ready),|(raw_valid & raw_ready)};
    reg [31:0] counts [0:4];
    assign wait_counts={counts[4],counts[3],counts[2],counts[1]};
    reg [BIN_BITS-1:0] phase;
    reg [31:0] ticks;
    reg initialized;
    reg [255:0] current_base,previous_base;
    wire [255:0] totals={gpif_stalls,tx_words,counts[4],counts[3],counts[2],counts[1],counts[0],ticks};
    reg [1:0] last_lsb;
    wire [1:0] lost=last_lsb ^ cycle_drop_lsb;
    reg [63:0] sample_tick;
    reg [31:0] sample_cycle0,sample_cycle1;
    integer i;
    always @(posedge sys_clk or negedge rst_sys_n)begin
        if(!rst_sys_n)begin
            initialized<=0;phase<=0;ticks<=0;current_base<=0;previous_base<=0;
            last_lsb<=0;sample_tick<=0;sample_cycle0<=0;sample_cycle1<=0;
            snapshot<=0;peak0<=0;peak1<=0;
            for(i=0;i<5;i=i+1)counts[i]<=0;
        end else begin
            phase<=phase+1'b1;ticks<=ticks+1'b1;
            for(i=0;i<5;i=i+1)if(events[i])counts[i]<=counts[i]+1'b1;
            if(level0>peak0)peak0<=level0;
            if(level1>peak1)peak1<=level1;
            // Keep the previous complete bin plus the current partial bin.
            // GPIF counters may already be running on a STREAM-only reset.
            initialized<=1;
            if(!initialized)begin current_base<=totals;previous_base<=totals;end
            else if(&phase)begin previous_base<=current_base;current_base<=totals;end
            last_lsb<=cycle_drop_lsb;
            sample_tick<=timestamp_now;sample_cycle0<=cycle0;sample_cycle1<=cycle1;
            if(|lost)begin
                snapshot[31:0]<=snapshot[31:0]+1'b1;
                snapshot[95:32]<=sample_tick;
                snapshot[127:96]<={4'd0,tx_level,13'd0,flag_a,lost};
                snapshot[255:128]<={level1,level0,sample_cycle1,sample_cycle0};
                for(i=0;i<8;i=i+1)
                    snapshot[256+i*32 +: 32]<=totals[i*32 +: 32]-previous_base[i*32 +: 32];
            end
        end
    end
endmodule
`default_nettype wire
