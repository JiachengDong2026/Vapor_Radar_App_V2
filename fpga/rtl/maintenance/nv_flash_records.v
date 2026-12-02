`default_nettype none
// Each record owns an erase sector. Its CRC covers schema, generation and payload.
// Publish only after reading the programmed bytes back, keeping the other copy intact.
module nv_flash_records #(parameter DIV=8, ID_RETRY_TICKS=100000)(
    input wire clk,rst_n,start, input wire [1:0] command, // 0 boot, 1 last, 2 default, 3 load default
    input wire [7:0] word_index,input wire word_write,input wire [31:0] word_in,
    output wire [31:0] word_out,output reg done,failed,output reg [1:0] source,
    input wire miso,output wire cs_n,sck,mosi
);
    localparam MAGIC=32'h56500101;
    localparam IDLE=0,ISSUE=1,WAIT_SPI=2,CHOOSE=3,MAKE_CRC=4,WAIT_IDENT=5;
    localparam IDENT=0,SCAN=1,LOAD=2,ENABLE=3,STATUS=4,ERASE=5,PROGRAM=6,VERIFY=7,FLAGS=8;
    reg [2:0] state;
    reg [3:0] phase;
    reg [1:0] cmd,slot,page;
    reg [3:0] good;
    reg [31:0] generation[0:3];
    reg [31:0] signature,sequence_word,stored_crc,crc;
    reg [23:0] id;
    reg [2:0] id_retries;
    reg [7:0] status_byte;
    reg [20:0] polls;
    reg erased,issued,mismatch;
    reg [9:0] cursor;
    // 253 payload words within a 1 KiB record. The last three are metadata.
    reg [31:0] image[0:255];
    assign word_out=image[word_index];
    wire [10:0] ix;
    wire [9:0] offset=phase==PROGRAM ? {page,ix[7:0]} : ix[9:0];
    wire [9:0] byte_addr=state==MAKE_CRC ? cursor : offset;
    wire [31:0] send_word=byte_addr[9:2]==253 ? MAGIC : byte_addr[9:2]==254 ? sequence_word :
        byte_addr[9:2]==255 ? stored_crc : image[byte_addr[9:2]];
    wire [7:0] tx=send_word >> {byte_addr[1:0],3'b0};
    function [31:0] crc_byte;
        input [31:0] prior; input [7:0] octet; integer bit_no; reg [31:0] v;
        begin v=prior^{24'b0,octet};for(bit_no=0;bit_no<8;bit_no=bit_no+1)v=(v>>1)^(v[0]?32'hedb88320:0);crc_byte=v;end
    endfunction
    function newest;
        input [31:0] a,b; begin newest=$signed(a-b)>0; end
    endfunction
    wire last_sel=good[1] && (!good[0] || newest(generation[1],generation[0]));
    wire def_sel=good[3] && (!good[2] || newest(generation[3],generation[2]));
    wire valid_record=signature==MAGIC && stored_crc==~crc;
    wire [7:0] opcode=phase==IDENT ? 8'h9f : phase==ENABLE ? 8'h06 : phase==STATUS ? 8'h05 :
        phase==FLAGS ? 8'h70 : phase==ERASE ? 8'hdc : phase==PROGRAM ? 8'h12 : 8'h13;
    wire has_address=phase==SCAN || phase==LOAD || phase==VERIFY || phase==ERASE || phase==PROGRAM;
    wire [31:0] address=32'h01fc0000+{14'b0,slot,16'b0}+(phase==PROGRAM ? {22'b0,page,8'b0} : 0);
    wire [11:0] count=phase==IDENT ? 3 : phase==FLAGS || phase==STATUS ? 1 : phase==PROGRAM ? 256 :
        phase==ERASE || phase==ENABLE ? 0 : 1024;
    wire receive,spi_done;wire [7:0] rx;
    u2_spi_transfer #(.DIV(DIV)) transfer(.clk(clk),.rst_n(rst_n),.start(state==ISSUE),.opcode(opcode),
        .use_address(has_address),.address(address),.count(count),.tx_byte(tx),.data_index(ix),
        .rx_valid(receive),.done(spi_done),.rx_byte(rx),.cs_n(cs_n),.sck(sck),.mosi(mosi),.miso(miso));
    reg [23:0] low_bytes;
    wire [31:0] received_word={rx,low_bytes};
    always @(posedge clk) begin
        if(word_write)image[word_index]<=word_in;
        else if(receive && phase==LOAD && ix[1:0]==3 && ix[9:2]<253)image[ix[9:2]]<=received_word;
    end
    task issue;input [3:0] next_phase;begin phase<=next_phase;state<=ISSUE;end endtask
    task finish;input error_flag;begin failed<=error_flag;done<=1;state<=IDLE;end endtask
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n)begin state<=IDLE;phase<=IDENT;done<=0;failed<=0;good<=0;id<=0;source<=0;end
        else begin
            done<=0;
            if(receive)begin
                status_byte<=rx;
                if(phase==IDENT)id<={id[15:0],rx};
                if(phase==SCAN || phase==LOAD)begin
                    if(ix<1020)crc<=crc_byte(crc,rx);
                    if(ix[1:0]!=3)low_bytes[ix[1:0]*8 +:8]<=rx;
                    else case(ix[9:2])253:signature<=received_word;254:sequence_word<=received_word;255:stored_crc<=received_word;endcase
                end
                if(phase==VERIFY && rx!=tx)mismatch<=1;
            end
            case(state)
                IDLE:if(start)begin
                    cmd<=command;failed<=0;page<=0;slot<=0;crc<=32'hffffffff;mismatch<=0;polls<=0;
                    if(command==0)begin id_retries<=0;good<=0;source<=0;issue(IDENT);end
                    else if(id!=24'h20bb19)finish(1);
                    else if(command==3)state<=CHOOSE;
                    else begin
                        slot<=command==1 ? {1'b0,!last_sel} : {1'b1,!def_sel};
                        sequence_word<=command==1 ? ((|good[1:0])?generation[{1'b0,last_sel}]+1:1) :
                            ((|good[3:2])?generation[{1'b1,def_sel}]+1:1);
                        cursor<=0;state<=MAKE_CRC;
                    end
                end
                MAKE_CRC:begin crc<=crc_byte(crc,tx);cursor<=cursor+1'b1;
                    if(cursor==1019)begin stored_crc<=~crc_byte(crc,tx);erased<=0;issued<=0;issue(FLAGS);end
                end
                // Startup can return FF on the first RDID. Release CS between probes.
                WAIT_IDENT:if(polls==ID_RETRY_TICKS-1)begin polls<=0;issue(IDENT);end
                    else polls<=polls+1'b1;
                ISSUE:state<=WAIT_SPI;
                WAIT_SPI:if(spi_done)case(phase)
                    IDENT:if(id==24'h20bb19)issue(SCAN);
                        else if(id==24'hffffff && id_retries!=7)begin
                            id_retries<=id_retries+1'b1;polls<=0;state<=WAIT_IDENT;
                        end else finish(1);
                    SCAN:begin good[slot]<=valid_record;generation[slot]<=sequence_word;crc<=32'hffffffff;
                        if(slot==3)state<=CHOOSE;else begin slot<=slot+1'b1;issue(SCAN);end
                    end
                    LOAD:if(valid_record)begin source<=slot[1]?2:1;finish(0);end else finish(1);
                    ENABLE:issue(STATUS);
                    STATUS:if(status_byte[0])begin polls<=polls+1'b1;if(&polls)finish(1);else issue(STATUS);end
                        else if(issued)issue(FLAGS);else if(!status_byte[1])finish(1);
                        else if(erased)issue(PROGRAM);else issue(ERASE);
                    ERASE,PROGRAM:begin issued<=1;polls<=0;issue(STATUS);end
                    FLAGS:if((status_byte&8'hfe)!=8'h80)finish(1);
                        else if(!issued)issue(ENABLE);
                        else begin issued<=0;
                            if(!erased)begin erased<=1;issue(ENABLE);end
                            else if(page!=3)begin page<=page+1'b1;issue(ENABLE);end
                            else issue(VERIFY);
                        end
                    VERIFY:begin if(!mismatch)begin good[slot]<=1;generation[slot]<=sequence_word;end finish(mismatch);end
                endcase
                CHOOSE:begin crc<=32'hffffffff;
                    if(cmd==0 && (|good[1:0]))begin slot<={1'b0,last_sel};issue(LOAD);end
                    else if(|good[3:2])begin slot<={1'b1,def_sel};issue(LOAD);end
                    else begin source<=0;finish(cmd!=0);end
                end
            endcase
        end
    end
endmodule
`default_nettype wire
