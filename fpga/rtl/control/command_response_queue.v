`default_nettype none
// The 1024-word decoder reply RAM sets the maximum reservation. A single
// decoder holds its command until its last beat is accepted by this FIFO.
module command_response_queue #(parameter integer WIDTH=239)(
    input wire clk, rst_n,
    output wire admit, pending,
    input wire s_valid,
    output wire s_ready,
    input wire [WIDTH-1:0] s_data,
    output reg m_valid,
    input wire m_ready,
    output reg [WIDTH-1:0] m_data
);
    localparam DEPTH = 2048, MAX_RESPONSE_WORDS = 1024;
    (* ram_style="block" *) reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [10:0] wr_ptr, rd_ptr;
    reg [11:0] level;
    wire push = s_valid && s_ready;
    wire prefetch = level != 0 && (!m_valid || m_ready);

    assign admit = rst_n && level <= DEPTH - MAX_RESPONSE_WORDS;
    assign pending = level != 0 || m_valid;
    assign s_ready = level < DEPTH;

    always @(posedge clk) begin
        if (push) mem[wr_ptr] <= s_data;
        if (prefetch) m_data <= mem[rd_ptr];
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            level <= 0;
            m_valid <= 0;
        end else begin
            if (push) wr_ptr <= wr_ptr + 1'b1;
            if (prefetch) rd_ptr <= rd_ptr + 1'b1;
            if (!m_valid || m_ready) m_valid <= prefetch;
            case ({push,prefetch})
                2'b10: level <= level + 1'b1;
                2'b01: level <= level - 1'b1;
                default: level <= level;
            endcase
        end
    end
endmodule
`default_nettype wire
