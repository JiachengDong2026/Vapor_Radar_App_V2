`default_nettype none
module u2_startup_bridge #(parameter integer SIMULATION=0)(
    input wire clk,rst_n,quiet,valid,wr,
    input wire [15:0] addr, input wire [31:0] wdata,
    output wire ready,error, output wire [31:0] rdata
);
    wire eos_raw,cs_n,sck,mosi;
    wire [3:0] di;
    (* ASYNC_REG="TRUE" *) reg [1:0] eos_sync;
    reg [6:0] prime;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin eos_sync<=0; prime<=0; end
        else begin
            eos_sync<={eos_sync[0],eos_raw};
            if (!eos_sync[1]) prime<=0;
            else if (!prime[6]) prime<=prime+1'b1;
        end
    end
    // Eight CCLK pulses with CS high before the first command. The SPI clock
    // stays low while idle. HOLD#/WP# stay released in single-lane SPI.
    generate if (SIMULATION==0) begin : g_hw
        STARTUPE3 u_startup(.CFGCLK(),.CFGMCLK(),.DI(di),.EOS(eos_raw),.PREQ(),
            .DO({2'b11,1'b0,mosi}),.DTS(4'b0010),.FCSBO(cs_n),.FCSBTS(1'b0),
            .GSR(1'b0),.GTS(1'b0),.KEYCLEARB(1'b1),.PACK(1'b0),
            .USRCCLKO(prime[6] ? sck : prime[2]),.USRCCLKTS(1'b0),
            .USRDONEO(1'b1),.USRDONETS(1'b1));
    end else begin : g_sim
        assign di=0; assign eos_raw=1;
    end endgenerate
    u2_update_regs #(.KEY_HASH(256'h930b00938c4aa33d73236c2431c0a8f367a9d962db626976ecde500e5eab03ea)) u_update(.clk(clk),.rst_n(rst_n),.quiet(quiet),.eos(prime[6]),
        .valid(valid),.wr(wr),.addr(addr),.wdata(wdata),.ready(ready),.error(error),
        .rdata(rdata),.miso(di[1]),.cs_n(cs_n),.sck(sck),.mosi(mosi));
endmodule
`default_nettype wire
