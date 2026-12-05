`default_nettype none
// One fixed mode-0 transaction, MSB first. The sequencer owns all opcodes.
// At 100 MHz DIV=4 gives 12.5 MHz SCK. Input is sampled near the end
// of the low phase, after the flash has driven it on the prior falling edge.
module u2_spi_transfer #(parameter integer DIV=4)(
    input wire clk, rst_n, start,
    input wire [7:0] opcode,
    input wire use_address,
    input wire [31:0] address,
    input wire [11:0] count,
    input wire [7:0] tx_byte,
    output wire [10:0] data_index,
    output reg rx_valid, done,
    output reg [7:0] rx_byte,
    output reg cs_n, sck, mosi,
    input wire miso
);
    localparam IDLE=0, LOAD=1, SHIFT=2, FINISH=3, GAP=4, PREFETCH=5;
    reg [2:0] state;
    reg [7:0] divider, tx_shift, rx_shift;
    reg [2:0] bit_index;
    reg [11:0] offset;
    wire [2:0] prefix=use_address ? 5 : 1;
    assign data_index=offset-prefix;
    reg [7:0] next_byte;
    always @* begin
        if (offset==0) next_byte=opcode;
        else if (offset>=prefix) next_byte=tx_byte;
        else case (offset)
            1: next_byte=address[31:24];
            2: next_byte=address[23:16];
            3: next_byte=address[15:8];
            default: next_byte=address[7:0];
        endcase
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state<=IDLE; divider<=0; cs_n<=1; sck<=0; mosi<=0;
            done<=0; rx_valid<=0; rx_byte<=0; bit_index<=0;
            offset<=0; tx_shift<=0; rx_shift<=0;
        end else begin
            done<=0; rx_valid<=0;
            case (state)
                IDLE: if (start) begin offset<=0; cs_n<=0; state<=PREFETCH; end
                PREFETCH: state<=LOAD;
                LOAD: begin
                    tx_shift<=next_byte; mosi<=next_byte[7]; bit_index<=7;
                    divider<=0; state<=SHIFT;
                end
                SHIFT: if (divider==DIV-1) begin
                    divider<=0; sck<=~sck;
                    if (!sck) rx_shift<={rx_shift[6:0],miso};
                    else if (bit_index!=0) begin
                        bit_index<=bit_index-1'b1; tx_shift<={tx_shift[6:0],1'b0}; mosi<=tx_shift[6];
                    end else begin
                        if (offset>=prefix) begin rx_byte<=rx_shift; rx_valid<=1; end
                        state<=FINISH;
                    end
                end else divider<=divider+1'b1;
                FINISH: if (offset+1==prefix+count) begin cs_n<=1; divider<=0; state<=GAP; end
                else begin offset<=offset+1'b1; state<=PREFETCH; end
                GAP: if (divider==DIV-1) begin state<=IDLE; done<=1; end
                else divider<=divider+1'b1;
                default: state<=IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
