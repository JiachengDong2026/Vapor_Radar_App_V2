`default_nettype none
// Device-side sequencer. Only the fixed register list can reach the system bus.
// Group masks let successful edits update their section without absorbing drafts
// or the shadow bank of a failed transaction in another section.
module nv_parameters #(parameter DIV=8)(input wire clk,rst_n,eos,quiet,maintenance_lock,
    input wire valid,wr,input wire [15:0] addr,input wire [31:0] wdata,
    output wire ready,error,output reg [31:0] rdata,output wire busy,output reg booting,
    output wire bus_valid,bus_write,output wire [31:0] bus_addr,bus_data,
    input wire bus_ready,bus_error,input wire [31:0] bus_rdata,
    input wire miso,output wire cs_n,sck,mosi);
    localparam [2:0] DATA=0,ORDER=1,CUSTOM=2,COMMIT=3,WAIT_CLEAR=4,ADC_IDLE=5,UNUSED=6;
    `include "nv_parameter_map.vh"
    localparam INIT=0,IDLE=1,CAPTURE=2,REPLAY=3,START_FLASH=4,FLASH=5,METADATA=6,GET_MASK=7;
    reg [3:0] state;
    reg [7:0] index;
    reg [1:0] command,flash_command,boot_source;
    reg [11:0] mask,saved_groups,previous_groups;
    reg [23:0] polls;
    reg [31:0] generation;
    reg failed,ack,ack_error,custom_mode,initial_capture,changed,retry_save;
    reg [7:0] fault_index;
    wire [22:0] step=instruction(index);
    wire [3:0] group_id=step[22:19];wire [2:0] kind=step[18:16];wire [15:0] target=step[15:0];
    wire control_step=kind==COMMIT || kind==WAIT_CLEAR || kind==ADC_IDLE;
    wire in_table=index<=LAST_STEP;
    wire selected=mask[group_id] && in_table;
    wire replay=state==REPLAY;
    reg [31:0] factory[0:252];wire [31:0] stored;
    wire use_factory=replay && !saved_groups[group_id];
    wire [31:0] setting=use_factory ? factory[index] : stored;
    wire skip=kind==UNUSED || !selected || (!replay && control_step) || (replay && kind==CUSTOM && !custom_mode);
    wire [15:0] active_addr=kind==ORDER ? target-16'h3c : // active profile, not upload shadow
        (kind==CUSTOM && (target[7:0]==8'he0 || target[7:0]==8'he4)) ? target+8 :
        (target[15:12]==5 && target[7:0]==8'h58) ? target+4 : target;
    assign bus_valid=(state==CAPTURE || replay) && !skip;
    assign bus_write=replay && kind!=WAIT_CLEAR && kind!=ADC_IDLE;
    assign bus_addr=replay ? target : active_addr;
    assign bus_data=!replay ? 32'h4e565244 : kind==COMMIT ? 4 : setting;
    wire accepted=bus_valid && bus_ready && !bus_error;
    wire [31:0] sampled=kind==ORDER ? (bus_rdata[31]?{28'd0,bus_rdata[3:0]}:0) : bus_rdata;
    wire capture_word=state==CAPTURE && (accepted || (initial_capture && skip));
    wire [31:0] captured=skip ? 0 : sampled;
    always @(posedge clk)if(initial_capture && capture_word)factory[index]<=captured;
    wire store_factory=replay && use_factory && (skip || accepted);
    wire [7:0] word_index=(state==METADATA || state==GET_MASK)?252:index;
    wire [31:0] word_in=state==METADATA ? {20'd0,saved_groups} : store_factory ? factory[index] : captured;
    wire flash_done,flash_error;wire [1:0] loaded_source;
    nv_flash_records #(.DIV(DIV)) records(.clk(clk),.rst_n(rst_n),.start(state==START_FLASH),.command(flash_command),
        .word_index(word_index),.word_write(capture_word || store_factory || state==METADATA),.word_in(word_in),
        .word_out(stored),.done(flash_done),.failed(flash_error),.source(loaded_source),
        .miso(miso),.cs_n(cs_n),.sck(sck),.mosi(mosi));
    assign busy=state!=IDLE;
    wire [1:0] requested=wdata[1:0];
    wire legal=addr==16'ha108 && wr && !busy && !maintenance_lock &&
        ((requested==1 && wdata[31:16]==0 && wdata[3:2]==0 && wdata[15:4]!=0) ||
         (wdata==2 && !retry_save) || (wdata==3 && quiet));
    assign ready=valid && ack;assign error=ready && ack_error;
    always @* case(addr)
        16'ha100:rdata=32'h4e560101;
        16'ha104:rdata={8'd0,fault_index,10'd0,boot_source,failed,booting,1'b0,busy};
        16'ha108:rdata=generation;
        default:rdata=0;
    endcase
    task finish;input bad;begin state<=IDLE;failed<=bad;booting<=0;generation<=generation+1;end endtask
    always @(posedge clk or negedge rst_n)begin
        if(!rst_n)begin state<=INIT;index<=0;generation<=0;boot_source<=0;booting<=1;failed<=0;ack<=0;ack_error<=0;
            command<=0;flash_command<=0;mask<=0;saved_groups<=0;previous_groups<=0;initial_capture<=0;fault_index<=0;retry_save<=0;end
        else begin
            ack<=valid && !ack;
            if(valid && !ack)ack_error<=wr ? !legal : addr!=16'ha100 && addr!=16'ha104 && addr!=16'ha108;
            case(state)
                INIT:if(eos)begin initial_capture<=1;index<=0;mask<=12'hfff;state<=CAPTURE;end
                IDLE:if(valid && !ack && legal)begin
                    command<=requested;failed<=0;fault_index<=0;index<=0;initial_capture<=0;
                    previous_groups<=saved_groups;polls<=0;
                    if(requested==1)begin mask<=wdata[15:4];changed<=retry_save || ((saved_groups&wdata[15:4])!=wdata[15:4]);state<=CAPTURE;end
                    else begin flash_command<=requested;state<=START_FLASH;end
                end
                CAPTURE,REPLAY:begin
                    if(bus_valid && bus_ready && bus_error)begin fault_index<=index;retry_save<=1;finish(1);end
                    else if(replay && accepted && ((kind==WAIT_CLEAR && bus_rdata[2]) || (kind==ADC_IDLE && (bus_rdata & 32'h1e)!=32'h12)))begin
                        polls<=polls+1'b1;if(&polls)begin fault_index<=index;finish(1);end
                    end else if(skip || accepted)begin
                        if(capture_word && !initial_capture && stored!=captured)changed<=1;
                        if(replay && kind==ORDER)custom_mode<=setting!=0;
                        polls<=0;index<=index+1'b1;
                        if(initial_capture && index==251)begin initial_capture<=0;flash_command<=0;state<=METADATA;end
                        else if(!initial_capture && index==LAST_STEP)begin
                            if(replay && command==0)finish(0);
                            else if(replay)begin saved_groups<=saved_groups|previous_groups;flash_command<=1;state<=METADATA;end
                            else if(changed || (capture_word && stored!=captured))begin saved_groups<=saved_groups|mask;flash_command<=1;retry_save<=1;state<=METADATA;end
                            else finish(0);
                        end
                    end
                end
                METADATA:state<=START_FLASH;
                START_FLASH:state<=FLASH;
                FLASH:if(flash_done)begin
                    if(flash_error)begin retry_save<=1;finish(1);end
                    else if(flash_command==0 || flash_command==3)begin
                        if(flash_command==0)boot_source<=loaded_source;
                        if(loaded_source==0)finish(0);else state<=GET_MASK;
                    end else begin if(flash_command==1)retry_save<=0;finish(0);end
                end
                GET_MASK:begin saved_groups<=stored[11:0];mask<=stored[11:0]|previous_groups;index<=0;polls<=0;state<=REPLAY;end
            endcase
        end
    end
endmodule
`default_nettype wire
