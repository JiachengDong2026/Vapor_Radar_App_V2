`include "register_map.vh"
`default_nettype none
// Maintenance register slave. No command register exposes arbitrary SPI bytes.
// Flash is in extended SPI protocol after normal x4 boot (x4 describes data width).
module u2_update_regs #(parameter integer SLOT_BYTES=32'h01680000, DIV=8,
    POLL_LIMIT=1000000, parameter [255:0] KEY_HASH=0)(
    input wire clk, rst_n, quiet, eos,
    input wire valid, wr, input wire [15:0] addr, input wire [31:0] wdata,
    output wire maintenance_lock, ready, error, output reg [31:0] rdata,
    input wire miso, output wire sck, cs_n, mosi
);
    // One USB block is eight 256-byte programs. Reads use one 2 KiB transaction.
    localparam PROBE=1, READ=2, ERASE=3, PROGRAM=4;
    localparam IDLE=0, ISSUE=1, WAIT_SPI=2;
    localparam RDID=8'h9f, RD4=8'h13, WREN=8'h06, RDSR=8'h05,
        ERASE4=8'hdc, PP4=8'h12, RDFSR=8'h70;
    reg [1:0] state;
    reg [7:0] opcode, failure, status_byte;
    reg [2:0] operation, page;
    reg [31:0] base, limit, polls, completed, written_words;
    reg [23:0] jedec;
    reg armed, issued, permit, checking, hash_start;
    reg [255:0] credential;
    reg [3:0] key_index;
    reg [28:0] idle_cycles;
    wire hash_done;
    wire [255:0] hash_result;
    u2_key_check u_check(.clk(clk),.rst_n(rst_n),.start(hash_start),
        .key_words(credential),.done(hash_done),.digest(hash_result));
    wire busy=state!=IDLE || checking;
    assign maintenance_lock=busy || armed || permit || key_index!=0;
    wire [10:0] ix;
    wire [10:0] bi=opcode==PP4 ? {page,ix[7:0]} : ix;
    wire [8:0] wi=bi[10:2];
    wire window=addr[15:11]==5'h15; // A800-AFFF
    reg bad;
    wire do_write=valid && wr && !bad;
    wire receive,spi_done;
    wire [7:0] byte_in;
    wire [31:0] spi_addr=base+{21'b0,page,8'b0};
    wire [11:0] count=opcode==RD4 ? 2048 : opcode==PP4 ? 256 : opcode==RDID ? 3 :
        (opcode==RDSR || opcode==RDFSR) ? 1 : 0;
    wire has_address=opcode==PP4 || opcode==RD4 || opcode==ERASE4;
    wire start=state==ISSUE;
    // Synchronous two-port RAM. Host acknowledges only after the read pipeline.
    (* ram_style="block" *) reg [31:0] mem [0:511];
    reg [31:0] host_word, spi_word;
    reg [23:0] pack_low;
    reg ack, saved_error;
    wire [7:0] tx_byte=opcode==PP4 ? (spi_word >> {bi[1:0],3'b0}) : 8'hff;
    always @(posedge clk) begin
        host_word<=mem[addr[10:2]]; spi_word<=mem[wi];
        if (do_write && !ack && window) mem[addr[10:2]]<=wdata;
        else if (receive && opcode==RD4 && ix[1:0]==3) mem[wi]<={byte_in,pack_low};
    end
    // Only one part-ready command is outstanding. A disconnect cannot queue the
    // next erase or block. A fresh probe/session is required after any error.
    wire legal_limit=wdata!=0 && wdata<=SLOT_BYTES && wdata[15:0]==0;
    wire identity=jedec==24'h20bb19;
    wire within_slot=base<SLOT_BYTES && base[10:0]==0;
    wire within_session=within_slot && base<limit;

    always @* begin
        bad=0; rdata=0;
        if (window) begin
            rdata=host_word;
            if (busy || (wr && (!armed || written_words!=addr[10:2]))) bad=1;
        end else if (addr[15:5]==11'h503) begin // A060..A07C, eight write-only words
            bad=!wr || busy || !quiet || !identity || armed || limit==0 || key_index!=addr[4:2];
        end else case (addr)
            16'ha000: begin rdata=`U2_API_SIGNATURE; bad=wr; end
            16'ha004: begin rdata=`U2_API_VERSION; bad=wr; end
            16'ha008: begin rdata={8'b0,failure,12'b0,quiet,eos,armed,busy}; bad=wr; end
            16'ha00c: begin rdata={8'b0,jedec}; bad=wr; end
            16'ha010: begin rdata=SLOT_BYTES; bad=wr; end
            16'ha014: begin rdata=limit; bad=wr && (busy || !quiet || !identity || !legal_limit); end
            16'ha018: begin rdata=base; bad=wr && (busy || wdata>=SLOT_BYTES || wdata[10:0]!=0); end
            16'ha01c: begin rdata=completed;
                if (wr) begin
                    bad=busy || !eos;
                    case (wdata)
                        PROBE: ;
                        READ: bad=bad || !identity || !within_slot;
                        ERASE: bad=bad || !armed || !quiet || !within_session || base[15:0]!=0;
                        PROGRAM: bad=bad || !armed || !quiet || !within_session || written_words!=512;
                        default: bad=1;
                    endcase
                end
            end
            16'ha020: bad=wr && (busy || (wdata!=0 && (wdata!=32'h55324152 || !quiet || !identity || !permit || limit==0)));
            16'ha024: begin rdata={24'b0,status_byte}; bad=wr; end
            default: bad=1;
        endcase
    end
    assign ready=valid && ack;
    assign error=saved_error;
    u2_spi_transfer #(.DIV(DIV)) spi(.clk(clk),.rst_n(rst_n),.start(start),.opcode(opcode),
        .use_address(has_address),.address(spi_addr),.count(count),.tx_byte(tx_byte),
        .data_index(ix),.rx_valid(receive),.done(spi_done),.rx_byte(byte_in),
        .cs_n(cs_n),.sck(sck),.mosi(mosi),.miso(miso));
    task finish;
        input [7:0] result;
        begin state<=IDLE; failure<=result; completed<=completed+1'b1;
            if (result!=0) begin armed<=0; limit<=0; end
        end
    endtask
    task next_op;
        input [7:0] op;
        begin opcode<=op; state<=ISSUE; end
    endtask
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            credential<=0; key_index<=0; hash_start<=0; checking<=0; permit<=0; idle_cycles<=0;
            saved_error<=0; ack<=0; armed<=0; jedec<=0; page<=0; operation<=0; base<=0; limit<=0;
            state<=IDLE; opcode<=0; failure<=0; completed<=0; polls<=0; issued<=0;
            written_words<=0; status_byte<=0; pack_low<=0;
        end else begin
            ack<=valid && !ack;
            if (valid && !ack) saved_error<=bad;
            hash_start<=0;
            if (hash_start) credential<=0;
            if (hash_done) begin checking<=0; permit<=quiet && KEY_HASH!=0 && hash_result==KEY_HASH; end
            if (state!=IDLE || (valid && wr && !bad)) idle_cycles<=0;
            else if (!idle_cycles[28]) idle_cycles<=idle_cycles+1'b1;
            if (!quiet || idle_cycles[28]) begin armed<=0; permit<=0; key_index<=0; end
            if (receive) begin
                status_byte<=byte_in;
                if (opcode==RDID) jedec<={jedec[15:0],byte_in};
                if (opcode==RD4) case(ix[1:0])
                    0: pack_low[7:0]<=byte_in;
                    1: pack_low[15:8]<=byte_in;
                    2: pack_low[23:16]<=byte_in;
                    default: ;
                endcase
            end
            if (do_write && !ack) begin
                if (window) written_words<=written_words+1'b1;
                else if (addr[15:5]==11'h503) begin
                    credential<={credential[223:0],wdata}; key_index<=key_index+1'b1;
                    if (key_index==7) begin hash_start<=1; checking<=1; key_index<=0; end
                end else case(addr)
                    16'ha014: begin limit<=wdata; armed<=0; permit<=0; key_index<=0; end
                    16'ha018: begin base<=wdata; written_words<=0; end
                    16'ha020: begin armed<=wdata!=0; permit<=0; written_words<=0; end
                    16'ha01c: begin
                        page<=0; polls<=0; issued<=0; operation<=wdata[2:0]; failure<=0; written_words<=0;
                        case(wdata)
                            PROBE: begin armed<=0; permit<=0; key_index<=0; limit<=0; jedec<=0; next_op(RDID); end
                            READ: next_op(RD4);
                            default: next_op(RDFSR);
                        endcase
                    end
                endcase
            end
            if (state==ISSUE) state<=WAIT_SPI;
            if (state==WAIT_SPI && spi_done) case(opcode)
                RDID: finish(identity ? 0 : 1);
                RD4: finish(0);
                RDFSR: if (status_byte!=8'h80 && status_byte!=8'h81) finish(2);
                    else if (!armed || !quiet) finish(3);
                    else if (!issued) next_op(WREN);
                    else if (operation==PROGRAM && page!=7) begin
                        page<=page+1'b1; polls<=0; issued<=0; next_op(WREN);
                    end else finish(0);
                WREN: next_op(RDSR);
                RDSR: if (status_byte[0]) begin
                        if (polls>=POLL_LIMIT) finish(4);
                        else begin polls<=polls+1'b1; next_op(RDSR); end
                    end else if (issued) next_op(RDFSR);
                    else if (!status_byte[1] || !armed || !quiet) finish(5);
                    else if (operation==PROGRAM) next_op(PP4);
                    else next_op(ERASE4);
                PP4,ERASE4: begin issued<=1; next_op(RDSR); end
                default: finish(6);
            endcase
        end
    end
endmodule
`default_nettype wire
