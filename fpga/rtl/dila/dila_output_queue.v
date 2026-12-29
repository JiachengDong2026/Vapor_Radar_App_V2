// Synchronous block-RAM FIFO with one registered output word.
module dila_output_fifo #(parameter WIDTH=34, parameter ADDRESS_BITS=13)(
    input wire clk, reset,
    input wire s_valid, output wire s_ready, input wire [WIDTH-1:0] s_data,
    output reg m_valid, input wire m_ready, output reg [WIDTH-1:0] m_data,
    output wire busy
);
    localparam DEPTH = 1 << ADDRESS_BITS;
    localparam RAM_STYLE = ADDRESS_BITS >= 16 ? "ultra" : "block";
    (* ram_style=RAM_STYLE *) reg [WIDTH-1:0] memory[0:DEPTH-1];
    reg [ADDRESS_BITS-1:0] write_address, read_address;
    reg [ADDRESS_BITS:0] used;
    wire write_word = s_valid && s_ready;
    wire load_output = (used != 0) && (!m_valid || m_ready);
    assign s_ready = used != DEPTH;
    assign busy = m_valid || (used != 0);
    always @(posedge clk) begin
        if (write_word) memory[write_address] <= s_data;
        if (load_output) m_data <= memory[read_address];
        if (reset) begin
            write_address <= 0;
            read_address <= 0;
            used <= 0;
            m_valid <= 0;
        end else begin
            if (write_word) write_address <= write_address + 1'b1;
            if (load_output) read_address <= read_address + 1'b1;
            used <= used + write_word - load_output;
            if (load_output) m_valid <= 1;
            else if (m_ready) m_valid <= 0;
        end
    end
endmodule

module dila_output_queue #(parameter integer WORD_BITS=13)(
    input wire clk, reset,
    input wire s_valid, output wire s_ready, input wire [31:0] s_data,
    input wire s_sof, s_last, input wire [127:0] s_metadata,
    output wire m_valid, input wire m_ready, output wire [31:0] m_data,
    output wire m_sof, m_last, output wire [127:0] m_metadata,
    output wire busy
);
    wire word_ready, descriptor_ready, word_valid, descriptor_valid;
    assign s_ready = word_ready && (!s_sof || descriptor_ready);
    assign m_valid = word_valid && descriptor_valid;
    dila_output_fifo #(.WIDTH(34),.ADDRESS_BITS(WORD_BITS)) words(
        .clk(clk), .reset(reset), .s_valid(s_valid && s_ready), .s_ready(word_ready),
        .s_data({s_sof,s_last,s_data}), .m_valid(word_valid), .m_ready(m_valid && m_ready),
        .m_data({m_sof,m_last,m_data}), .busy(busy));
    dila_output_fifo #(.WIDTH(128), .ADDRESS_BITS(8)) descriptors(
        .clk(clk), .reset(reset), .s_valid(s_valid && s_ready && s_sof), .s_ready(descriptor_ready),
        .s_data(s_metadata), .m_valid(descriptor_valid), .m_ready(m_valid && m_ready && m_last),
        .m_data(m_metadata), .busy());
endmodule
