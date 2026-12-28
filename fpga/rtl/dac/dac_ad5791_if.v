`include "project_defs.vh"
`include "register_map.vh"
`include "error_codes.vh"
`default_nettype none
module dac_ad5791_if #(
    parameter integer SYS_CLK_HZ=`SYS_CLK_HZ,
    parameter [31:0] BASE_ADDR=`REG_BASE_DAC0,
    parameter [15:0] MODULE_ID=16'h0012
)(
    input wire dac_clk,dac_phase_clk,dac_pad_clk,
    input wire sys_clk,input wire rst_sys_n,input wire enable,
    input wire [63:0] timestamp_now,input wire time_sync_valid,input wire stream_active,
    input wire cfg_valid,input wire cfg_write,input wire [31:0] cfg_addr,
    input wire [31:0] cfg_wdata,input wire [3:0] cfg_wstrb,
    output wire cfg_ready,output reg [31:0] cfg_rdata,output reg cfg_error,
    input wire [31:0] dac_sample,input wire dac_sample_valid,output wire dac_sample_ready,
    output wire link_initialized,output wire operational,output wire [31:0] max_update_hz,
    input wire [31:0] active_update_hz,output wire sample_applied,
    output wire dac_sclk,output wire dac_sync_n,output wire dac_sdin,input wire dac_sdo,
    output reg dac_rst_n,output reg dac_clr_n,output wire dac_ldac_n,
    output reg [3:0] cfg_error_code
);
    localparam integer SERIAL_HZ=24600000;
    localparam integer DDR_SPI_REQUEST_HZ=22222223;
    localparam integer DDR_PERIOD=113;
    localparam integer FAST_PERIOD=125;
    localparam integer MAX_SPI_REQUEST_HZ=20000000;
    localparam integer DEFAULT_HALF=(SYS_CLK_HZ+2*MAX_SPI_REQUEST_HZ-1)/(2*MAX_SPI_REQUEST_HZ);
    localparam integer DEFAULT_TICKS=(DEFAULT_HALF*492+99)/100;
    localparam integer RESET_TICKS=(SYS_CLK_HZ/1000000)+1;
    localparam integer CLEAR_TICKS=(SYS_CLK_HZ+9999999)/10000000;
    reg ctl_enable;
    reg [31:0] sh_ctrl,sh_clear,sh_min,sh_max,sh_spi,sh_gain,sh_offset;
    reg [31:0] a_ctrl,a_clear,a_min,a_max,a_gain,a_offset,a_spi,a_cap;
    reg [31:0] p_ctrl,p_clear,p_min,p_max,p_gain,p_offset,p_spi,p_half,p_actual;
    reg [31:0] last_code,write_count,error_bits,clamp_count;
    reg [3:0] calc;
    reg calc_error,div_start;
    reg [95:0] div_num,div_den;
    wire div_busy,div_done;
    wire [95:0] div_q,div_rem;
    reg [3:0] state;
    localparam ST_RESET=0,ST_SETTLE=1,ST_INIT=2,ST_IDLE=3,ST_MAP1=4,ST_MAP2=5,ST_MAP3=6,
               ST_INIT_WAIT=7,ST_CLEAR=8,ST_POST=9;
    reg [31:0] count;
    reg [2:0] init_index;
    reg initialized,fast_allowed,ddr_allowed,serial_allowed;
    reg [1:0] mode;
    wire serial_selected=serial_allowed && active_update_hz>SYS_CLK_HZ/DDR_PERIOD;
    wire ddr_selected=ddr_allowed && active_update_hz>SYS_CLK_HZ/FAST_PERIOD;
    wire invalid_spi=sh_spi==0 || (sh_spi>MAX_SPI_REQUEST_HZ &&
        !(SYS_CLK_HZ==100000000 && (sh_spi==DDR_SPI_REQUEST_HZ || sh_spi==SERIAL_HZ)));
    wire fast_selected=fast_allowed && active_update_hz>a_cap;
    reg [23:0] mailbox;
    reg [33:0] half_units;
    reg [31:0] spi_ticks;
    reg [1:0] frame_mode;
    reg posted;
    wire taken,finished;
    (* ASYNC_REG="TRUE" *) reg [1:0] taken_sys,finished_sys;
    reg retired;
    wire complete=finished_sys[1]!=retired;
    reg [1:0] outstanding;
    wire occupied=outstanding!=0;
    wire busy=state!=ST_IDLE || occupied;
    wire slot_free=posted==taken_sys[1];
    reg [19:0] tx_code;
    reg [51:0] map_product;
    reg [63:0] gain_product;
    reg signed [65:0] adjusted;
    wire hit=cfg_addr[31:8]==BASE_ADDR[31:8];
    wire [7:0] ofs=cfg_addr[7:0];
    wire [31:0] mask={{8{cfg_wstrb[3]}},{8{cfg_wstrb[2]}},{8{cfg_wstrb[1]}},{8{cfg_wstrb[0]}}};
    wire [31:0] merged=(cfg_rdata & ~mask)|(cfg_wdata & mask);
    wire control=hit && cfg_write && ofs==`REG_OFS_CONTROL;
    wire commit_req=control && cfg_wstrb[0] && cfg_wdata[2];
    // Validation belongs to the held request, until its ready handshake.
    wire cancel_calc=calc!=0 && (!cfg_valid || !commit_req);
    reg known,writable;
    // Let an isolated LAST_CODE / WRITE_COUNT read after SYNC see the returned
    // completion. Never stall streaming telemetry or an arbitrarily slow SPI.
    reg [2:0] read_wait;
    wire drain_read=cfg_valid && hit && !cfg_write && !stream_active && occupied &&
        (ofs==`REG_DAC_LAST_CODE || ofs==`REG_DAC_WRITE_COUNT) && read_wait<4;
    always @(posedge sys_clk)begin
        if(!rst_sys_n || !drain_read)read_wait<=0;
        else read_wait<=read_wait+1'b1;
    end
    assign cfg_ready=cfg_valid && hit && !drain_read && (!commit_req || calc==7 || stream_active || busy);
    wire access=cfg_valid && cfg_ready;
    wire soft_reset=access && !cfg_error && control && cfg_wstrb[0] && cfg_wdata[1];
    wire clear_req=access && !cfg_error && control && cfg_wstrb[0] && cfg_wdata[4];
    wire commit_apply=access && !cfg_error && commit_req && calc==7;
    assign link_initialized=initialized;
    assign operational=enable && ctl_enable && initialized && calc==0;
    assign dac_sample_ready=operational && state==ST_IDLE && slot_free && outstanding<2 && !commit_req && !clear_req && !soft_reset;
    assign max_update_hz=serial_allowed ? 1000000 : ddr_allowed ? (SYS_CLK_HZ+DDR_PERIOD-1)/DDR_PERIOD :
        fast_allowed ? SYS_CLK_HZ/FAST_PERIOD : a_cap;
    assign dac_ldac_n=1'b0;
    // Completion is returned only after the pad update, never on mailbox acceptance.
    assign sample_applied=rst_sys_n && !soft_reset && initialized && complete;
    wms_unsigned_divider divider(.clk(sys_clk),.rst_n(rst_sys_n && !soft_reset && !cancel_calc),.start(div_start),
        .numerator(div_num),.denominator(div_den),.busy(div_busy),.done(div_done),.quotient(div_q),.remainder(div_rem));
    always @* begin
        cfg_rdata=0;known=1;writable=0;
        case(ofs)
            `REG_OFS_ID_VERSION:cfg_rdata={MODULE_ID,8'd1,8'd6};
            `REG_OFS_CONTROL:begin cfg_rdata={31'd0,ctl_enable};writable=1;end
            `REG_OFS_STATUS:begin
                cfg_rdata[0]=ctl_enable;cfg_rdata[1]=initialized;cfg_rdata[2]=calc!=0;
                cfg_rdata[3]=busy;cfg_rdata[4]=initialized;cfg_rdata[7]=|error_bits;cfg_rdata[8]=time_sync_valid;
            end
            `REG_OFS_ERROR:begin cfg_rdata=error_bits;writable=1;end
            `REG_DAC_DEVICE_CTRL:begin cfg_rdata=sh_ctrl;writable=1;end
            `REG_DAC_CLEAR_CODE:begin cfg_rdata=sh_clear;writable=1;end
            `REG_DAC_MIN_CODE:begin cfg_rdata=sh_min;writable=1;end
            `REG_DAC_MAX_CODE:begin cfg_rdata=sh_max;writable=1;end
            `REG_DAC_LAST_CODE:cfg_rdata=last_code;
            `REG_DAC_SPI_CLK_HZ:begin cfg_rdata=sh_spi;writable=1;end
            `REG_DAC_WRITE_COUNT:cfg_rdata=write_count;
            `REG_DAC_SPI_ERROR_COUNT:cfg_rdata=0;
            `REG_DAC_DEVICE_ID_RAW:cfg_rdata=0;
            8'h34:begin cfg_rdata=sh_gain;writable=1;end
            8'h38:begin cfg_rdata=sh_offset;writable=1;end
            `REG_DAC_SPI_CLK_HZ_ACT:cfg_rdata=serial_selected ? SERIAL_HZ : ddr_selected ? 22222222 : fast_selected ? MAX_SPI_REQUEST_HZ : a_spi;
            `REG_DAC_MAX_UPDATE_HZ:cfg_rdata=max_update_hz;
            8'h44:begin cfg_rdata=clamp_count;writable=1;end
            default:known=0;
        endcase
        cfg_error=0;
        if(cfg_valid && hit)begin
            cfg_error=!known || |cfg_addr[1:0] || (cfg_write && !writable);
            if(control && |(cfg_wdata & mask & 32'hffffffe0))cfg_error=1;
            if(control && cfg_wstrb[0] && cfg_wdata[4] && (busy || stream_active))cfg_error=1;
            if(commit_req && (stream_active || busy || (calc==7 && calc_error)))cfg_error=1;
        end
    end
    always @*begin
        cfg_error_code=0;
        if(cfg_valid && hit && cfg_error)begin
            if(!known || |cfg_addr[1:0])cfg_error_code=5;
            else if(cfg_write && !writable)cfg_error_code=6;
            else if(control && |(cfg_wdata & mask & 32'hffffffe0))cfg_error_code=7;
            else if((control && cfg_wstrb[0] && cfg_wdata[4] && (busy || stream_active)) ||
                    (commit_req && (stream_active || busy)))cfg_error_code=8;
            else cfg_error_code=7;
        end
    end
    // The bundled data remains stable until acknowledged. At most one frame on
    // the wire plus one sample in the mapper. No combinational clock or pad mux.
    (* DONT_TOUCH="TRUE" *) reg link_reset_n=0;
    reg [19:0] head_code,tail_code;
    wire posting=state==ST_POST && slot_free && (outstanding!=2 || complete);
    always @(posedge sys_clk)begin
        if(!rst_sys_n || soft_reset || !initialized)begin
            outstanding<=0;head_code<=0;tail_code<=0;
        end else begin
            case({posting,complete})
                2'b10:outstanding<=outstanding+1'b1;
                2'b01:outstanding<=outstanding-1'b1;
                default:begin end
            endcase
            if(complete)head_code<=tail_code;
            if(posting)begin
                if(!occupied || (complete && outstanding==1))head_code<=tx_code;
                else tail_code<=tx_code;
            end
        end
    end
    always @(posedge sys_clk)begin
        link_reset_n<=rst_sys_n && !soft_reset;
        if(!rst_sys_n || soft_reset || !link_reset_n)begin
            taken_sys<=0;finished_sys<=0;retired<=0;
        end else begin
            taken_sys<={taken_sys[0],taken};finished_sys<={finished_sys[0],finished};
            retired<=finished_sys[1];
        end
    end
    (* KEEP_HIERARCHY="yes" *) dac_serial_link link(.clk(dac_clk),.phase_clk(dac_phase_clk),.pad_clk(dac_pad_clk),.reset_n(link_reset_n),
        .request(posted),.word(mailbox),.mode(frame_mode),.half_units(half_units),
        .taken(taken),.finished(finished),.sclk(dac_sclk),.sync_n(dac_sync_n),.sdin(dac_sdin));
    task init_write;
        input [23:0] frame;
        begin
            mailbox<=frame;frame_mode<=0;posted<=!posted;state<=ST_INIT_WAIT;
        end
    endtask
    always @(posedge sys_clk)begin
        if(!rst_sys_n || soft_reset)begin
            ctl_enable<=0;sh_ctrl<=32'h312;sh_clear<=32'h80000;sh_min<=0;sh_max<=32'hfffff;
            sh_spi<=MAX_SPI_REQUEST_HZ;sh_gain<=32'h40000000;sh_offset<=0;
            a_ctrl<=32'h312;a_clear<=32'h80000;a_min<=0;a_max<=32'hfffff;
            a_gain<=32'h40000000;a_offset<=0;
            fast_allowed<=SYS_CLK_HZ==100000000;ddr_allowed<=0;serial_allowed<=0;mode<=0;
            a_spi<=246000000/DEFAULT_TICKS;spi_ticks<=DEFAULT_TICKS;a_cap<=SYS_CLK_HZ/(48*DEFAULT_HALF+20);
            p_ctrl<=0;p_clear<=0;p_min<=0;p_max<=0;p_gain<=0;p_offset<=0;p_spi<=0;p_half<=0;p_actual<=0;
            last_code<=0;write_count<=0;error_bits<=0;clamp_count<=0;
            calc<=0;calc_error<=0;div_start<=0;div_num<=0;div_den<=1;
            state<=ST_RESET;count<=RESET_TICKS-1;init_index<=0;initialized<=0;
            mailbox<=0;posted<=0;frame_mode<=0;half_units<=DEFAULT_TICKS*50;tx_code<=0;map_product<=0;gain_product<=0;adjusted<=0;
            dac_rst_n<=0;dac_clr_n<=1;
        end else begin
            div_start<=0;
            if(sample_applied)begin last_code<={12'd0,head_code};write_count<=write_count+1'b1;end
            if(access)begin
                if(cfg_error)error_bits<=error_bits|`ERR_CONFIG_RANGE;
                else if(cfg_write)case(ofs)
                    `REG_OFS_CONTROL:if(cfg_wstrb[0])ctl_enable<=cfg_wdata[0];
                    `REG_OFS_ERROR:error_bits<=error_bits & ~(cfg_wdata & mask);
                    `REG_DAC_DEVICE_CTRL:sh_ctrl<=merged;
                    `REG_DAC_CLEAR_CODE:sh_clear<=merged;
                    `REG_DAC_MIN_CODE:sh_min<=merged;
                    `REG_DAC_MAX_CODE:sh_max<=merged;
                    `REG_DAC_SPI_CLK_HZ:sh_spi<=merged;
                    8'h34:sh_gain<=merged;
                    8'h38:sh_offset<=merged;
                    8'h44:clamp_count<=clamp_count & ~(cfg_wdata & mask);
                    default:begin end
                endcase
            end
            if(calc==0 && cfg_valid && commit_req && !stream_active && !busy)begin
                p_ctrl<=sh_ctrl;p_clear<=sh_clear;p_min<=sh_min;p_max<=sh_max;
                p_gain<=sh_gain;p_offset<=sh_offset;p_spi<=sh_spi;
                calc_error<=invalid_spi || sh_min>sh_max || |sh_min[31:20] ||
                    |sh_max[31:20] || |sh_clear[31:20] || sh_clear<sh_min || sh_clear>sh_max ||
                    |(sh_ctrl & 32'hfffffc01) || !sh_ctrl[4] || !sh_ctrl[1] ||
                    (sh_ctrl[9:6]!=0 && sh_ctrl[9:6]!=9 && sh_ctrl[9:6]!=10 && sh_ctrl[9:6]!=11 && sh_ctrl[9:6]!=12);
                if(invalid_spi)calc<=7;
                else begin div_num<=SYS_CLK_HZ;div_den<={63'd0,sh_spi,1'b0};div_start<=1;calc<=1;end
            end
            if(cancel_calc)begin calc<=0;calc_error<=0;div_start<=0;end
            else case(calc)
                1:if(div_done)begin p_half<=div_q[31:0]+(|div_rem);calc<=2;end
                2:begin div_num<=p_half*96'd492;div_den<=100;div_start<=1;calc<=6;end
                6:if(div_done)begin spi_ticks<=div_q[31:0]+(|div_rem);calc<=8;end
                8:begin div_num<=246000000;div_den<=spi_ticks;div_start<=1;calc<=3;end
                3:if(div_done)begin p_actual<=div_q[31:0];calc<=4;end
                4:begin div_num<=SYS_CLK_HZ;div_den<=p_half*96'd48+96'd20;div_start<=1;calc<=5;end
                5:if(div_done)begin calc<=7;end
                7:if(access)begin calc<=0;end
                default:begin end
            endcase
            if(commit_apply)begin
                a_ctrl<=p_ctrl;a_clear<=p_clear;a_min<=p_min;a_max<=p_max;a_gain<=p_gain;a_offset<=p_offset;
                fast_allowed<=SYS_CLK_HZ==100000000 && p_spi>=MAX_SPI_REQUEST_HZ;
                ddr_allowed<=SYS_CLK_HZ==100000000 && p_spi>=DDR_SPI_REQUEST_HZ;
                serial_allowed<=SYS_CLK_HZ==100000000 && p_spi==SERIAL_HZ;
                half_units<=spi_ticks*34'd50;
                a_spi<=p_actual;a_cap<=div_q[31:0];
                initialized<=0;init_index<=0;state<=ST_INIT;
            end else if(clear_req)begin dac_clr_n<=0;state<=ST_CLEAR;count<=CLEAR_TICKS-1;end
            else case(state)
                ST_RESET:if(count==0)begin dac_rst_n<=1;count<=RESET_TICKS-1;state<=ST_SETTLE;end else count<=count-1'b1;
                ST_SETTLE:if(count==0)state<=ST_INIT;else count<=count-1'b1;
                ST_INIT:case(init_index)
                    0:init_write({4'h2,a_ctrl[19:0]|20'h0000c});
                    1:init_write({4'h3,a_clear[19:0]});
                    2:init_write({4'h1,a_clear[19:0]});
                    3:init_write({4'h2,a_ctrl[19:0]});
                    default:begin initialized<=1;state<=ST_IDLE;end
                endcase
                ST_IDLE:if(dac_sample_valid && dac_sample_ready)begin
                    // Hold this choice through the entire frame, even on WMS reset/retune.
                    mode<=serial_selected ? 3 : ddr_selected ? 2 : fast_selected ? 1 : 0;
                    map_product<=(dac_sample^32'h80000000)*20'hfffff;state<=ST_MAP1;
                end
                ST_MAP1:begin gain_product<=((map_product+52'd2147483648)>>32)*a_gain;state<=ST_MAP2;end
                ST_MAP2:begin adjusted<=$signed({2'b0,(gain_product+64'd536870912)>>30})+$signed({{34{a_offset[31]}},a_offset});state<=ST_MAP3;end
                ST_MAP3:begin
                    if(adjusted<$signed({34'd0,a_min}))begin tx_code<=a_min[19:0];clamp_count<=clamp_count+1'b1;end
                    else if(adjusted>$signed({34'd0,a_max}))begin tx_code<=a_max[19:0];clamp_count<=clamp_count+1'b1;end
                    else tx_code<=adjusted[19:0];
                    state<=ST_POST;
                end
                ST_POST:if(posting)begin
                    mailbox<={4'h1,tx_code};frame_mode<=mode;posted<=!posted;state<=ST_IDLE;
                end
                ST_INIT_WAIT:if(complete)begin
                    if(init_index==2)last_code<=a_clear;
                    init_index<=init_index+1'b1;state<=ST_INIT;
                end
                ST_CLEAR:if(count==0)begin dac_clr_n<=1;last_code<=a_clear;state<=ST_IDLE;end else count<=count-1'b1;
                default:state<=ST_RESET;
            endcase
        end
    end
endmodule

// One phase accumulator for legacy SPI dividers. Each half-edge is quantized
// to 1/246 MHz; carry the fractional remainder across the whole transfer.
// 1M frame = 246 ticks: 23*10 + 2 setup + 1.2 hold + 12.8 high.
module dac_serial_link(
    input wire clk,phase_clk,pad_clk,reset_n,request,input wire [23:0] word,
    input wire [1:0] mode,input wire [33:0] half_units,
    output reg taken,finished,output wire sclk,sync_n,sdin
);
    (* ASYNC_REG="TRUE" *) reg [2:0] release_pipe,req;
    always @(posedge clk or negedge reset_n)
        if(!reset_n)release_pipe<=0;
        else release_pipe<={release_pipe[1:0],1'b1};
    wire live=release_pipe[2];
    always @(posedge clk)if(!live)req<=0;else req<={req[1:0],request};
    // Capture the bundled word once, independently of the shift register CE.
    // Three request stages provide >12ns settling against the 6ns path bound.
    (* DONT_TOUCH="TRUE" *) reg [23:0] captured_word;
    (* DONT_TOUCH="TRUE" *) reg [1:0] captured_mode;
    (* DONT_TOUCH="TRUE" *) reg [33:0] captured_half;
    reg captured;
    always @(posedge clk)begin
        if(!live)captured<=0;
        else if(req[2]!=captured)begin
            captured_word<=word;captured_mode<=mode;captured_half<=half_units;
            captured<=req[2];
        end
    end
    reg [4:0] remaining;
    reg [22:0] shift;
    reg [33:0] delay_count,high_time,low_time;
    reg [3:0] guard;
    reg [2:0] lead;
    reg ck,sy,di;
    (* IOB="TRUE" *) reg out_ck=1,out_di=0;
    // Assert both halves together. On release, D2 goes high first (0.2 T
    // after D1); D1 follows on the next rising edge to keep SYNC high.
    reg sync_first=1;
    always @(posedge clk)begin
        if(!live)sync_first<=1;
        else if(remaining!=0 && lead==1)sync_first<=0;
        else if(sy)sync_first<=1;
    end
    ODDRE1 #(.SRVAL(1'b1)) u_sync(.C(phase_clk),.D1(sync_first),.D2(sy),.SR(1'b0),.Q(sync_n));
    always @(posedge pad_clk)begin out_ck<=ck;out_di<=di;end
    assign sclk=out_ck;
    assign sdin=out_di;
    always @(posedge clk)begin
        if(!live)begin
            taken<=0;finished<=0;remaining<=0;shift<=0;guard<=0;lead<=0;
            ck<=1;sy<=1;di<=0;delay_count<=0;high_time<=0;low_time<=0;
        end else if(remaining!=0)begin
            if(lead!=0)begin lead<=lead-1'b1;if(lead==1)sy<=0;end
            if(delay_count>100)delay_count<=delay_count-100;
            else if(ck)begin
                ck<=0;delay_count<=delay_count+low_time-100;
            end else begin
                ck<=1;remaining<=remaining-1'b1;
                delay_count<=delay_count+high_time-100;
                if(remaining!=1)begin di<=shift[22];shift<={shift[21:0],1'b0};end
            end
            if(!ck && remaining==1 && !sy)begin
                sy<=1;guard<=9;
            end
        end else if(guard==0 && captured!=taken)begin
            taken<=captured;remaining<=24;di<=captured_word[23];shift<=captured_word[22:0];
            lead<=3;delay_count<=captured_mode==0 ? captured_half : 500;
            case(captured_mode)
                3:begin high_time<=500;low_time<=500;end
                2:begin high_time<=607;low_time<=500;end
                1:begin high_time<=730;low_time<=500;end
                default:begin high_time<=captured_half;low_time<=captured_half;end
            endcase
        end
        if(live && guard!=0)begin
            guard<=guard-1'b1;
            if(guard==8)finished<=taken;
        end
    end
endmodule
`default_nettype wire
