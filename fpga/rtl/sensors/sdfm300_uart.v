`timescale 1ns/1ps
`include "sensor_cfg_codes.vh"
`include "project_defs.vh"
`include "register_map.vh"
`include "error_codes.vh"
// CONTROL gates local reception. Only an explicit DEVICE_COMMAND can start ranging.
module sdfm300_uart #(
    parameter integer SYS_CLK_HZ=100_000_000,
    parameter integer FIFO_DEPTH=256,
    parameter integer BOOT_STOP_TICKS=SYS_CLK_HZ/2,
    parameter integer QUIET_TICKS=SYS_CLK_HZ/10,
    parameter integer HOST_TICKS=6*SYS_CLK_HZ,
    parameter integer TX_TICKS=SYS_CLK_HZ/50
)(
    input wire sys_clk, rst_sys_n,
    input wire host_kick,host_stop,
    input wire uart_rxd, output wire uart_txd,
    input wire [63:0] timestamp_now,
    input wire time_sync_valid, input wire [31:0] time_sync_seq,
    input wire cfg_valid, cfg_write,
    input wire [31:0] cfg_addr, cfg_wdata, input wire [3:0] cfg_wstrb,
    output wire cfg_ready, output reg [31:0] cfg_rdata, output reg cfg_error,
    output wire m_valid, input wire m_ready,
    output wire [31:0] m_data, output wire [3:0] m_keep,
    output wire m_sof, m_last,
    output wire [15:0] m_source_id, m_msg_id,
    output wire [63:0] m_timestamp,
    output wire [31:0] m_cycle_id, m_flags,
    output wire monitor_online,
    output wire [31:0] monitor_errors,monitor_drop_count,monitor_fifo_level,
    output reg [3:0] cfg_error_code
);
    reg enabled;
    reg [31:0] merged;
    reg [31:0] baud, timeout_ticks, gap_ticks;
    reg [31:0] errors, frames, checksums, invalids, drops, timeouts, formats;
    reg [31:0] last_distance, offline_count;
    reg distance_valid, online, overflow_pending;
    wire selected=(cfg_addr[31:8]==(`REG_BASE_SDFM300 >> 8));
    wire [7:0] offset=cfg_addr[7:0];
    wire write_access=cfg_valid && cfg_ready && cfg_write && !cfg_error;
    reg soft_reset, clear_fifo;
    always @(posedge sys_clk) begin
        if (!rst_sys_n) begin soft_reset<=0; clear_fifo<=0; end
        else begin
            soft_reset<=write_access && offset==`REG_OFS_CONTROL && cfg_wstrb[0] && cfg_wdata[1];
            clear_fifo<=write_access && offset==`REG_OFS_CONTROL && cfg_wstrb[0] && cfg_wdata[3];
        end
    end
    wire local_rst_n=rst_sys_n && !soft_reset;
    assign cfg_ready=cfg_valid && selected;
    reg command_busy, command_sent, command_start;
    localparam [3:0] STOP_ATTEMPTS=10;
    localparam [2:0] STOP_PENDING=0,STOP_TX=1,STOP_WAIT=2,IDLE_STOPPED=3,
        START_TX=4,WAIT_FRAME=5,RUNNING=6,ERROR_STOP=7;
    localparam [3:0] STOP_SEND_FAIL=1,STOP_TIMEOUT=2,STOP_BAD_RX=3,
        START_SEND_FAIL=4,START_TIMEOUT=5,BAD_FRAME=6,LINK_LOST=7,HOST_LOST=8;
    reg [2:0] state;
    reg [3:0] retries,last_error;
    reg [31:0] delay_ticks,quiet_count,host_age,tx_age,start_count,stop_count;
    reg boot_guard,stop_pending,bad_rx,recovered;
    wire host_command=write_access && offset==`REG_SDFM300_DEVICE_COMMAND;
    wire start_command=host_command && cfg_wdata==`SDFM300_COMMAND_START;
    wire stop_command=host_command && cfg_wdata==`SDFM300_COMMAND_STOP;
    wire disable_rx=write_access && offset==`REG_OFS_CONTROL && cfg_wstrb[0] && !cfg_wdata[0];
    wire baud_change=write_access && offset==`REG_SDFM300_BAUD && merged!=baud;
    wire ranging=state==START_TX || state==WAIT_FRAME || state==RUNNING;
    wire running=state==RUNNING;
    wire host_expired=ranging && !host_kick && host_age>=HOST_TICKS-1;
    wire init_done=state==IDLE_STOPPED || ranging;
    reg [2:0] command_index;
    reg [31:0] tx_command_count;
    reg [7:0] tx_data;
    wire tx_ready, tx_done;
    wire tx_valid=command_busy && command_index<6;
    wire sent=command_busy && command_index==6 && tx_done;
    wire tx_fail=command_busy && !sent && tx_age>=TX_TICKS-1;
    always @* begin
        case(command_index)
            0: tx_data=8'h5a;
            1: tx_data=8'h0a;
            2: tx_data=8'h02;
            3: tx_data=command_start ? 8'h02 : 8'h00;
            4: tx_data=8'h00;
            default: tx_data=command_start ? 8'hf1 : 8'hf3;
        endcase
    end
    uart_tx #(.SYS_CLK_HZ(SYS_CLK_HZ)) u_tx(
        .sys_clk(sys_clk),.rst_sys_n(local_rst_n),.enable(!tx_fail),.baud_hz(baud),
        .data_bits(4'd8),.parity_mode(2'd0),.stop_bits(2'd1),
        .byte_valid(tx_valid),.byte_ready(tx_ready),.byte_data(tx_data),
        .txd(uart_txd),.busy(),.frame_done_pulse(tx_done));
    wire rx_valid,rx_start,rx_error,rx_parity,rx_busy;
    wire [7:0] rx_data;
    uart_rx #(.SYS_CLK_HZ(SYS_CLK_HZ)) u_rx(
        .sys_clk(sys_clk),.rst_sys_n(local_rst_n),.enable(1'b1),.baud_hz(baud),
        .data_bits(4'd8),.parity_mode(2'd0),.stop_bits(2'd1),.rxd(uart_rxd),
        .byte_valid(rx_valid),.byte_ready(1'b1),.byte_data(rx_data),.byte_start_pulse(rx_start),
        .framing_error_pulse(rx_error),.parity_error_pulse(rx_parity),.busy(rx_busy));
    wire frame_event,distance_event,checksum_event,invalid_event,format_event,timeout_event;
    wire [31:0] parsed_distance;
    wire [63:0] parsed_timestamp;
    wire parsed_sync;
    // Do not let a byte whose start bit preceded TX completion seed a new frame.
    reg fresh_rx;
    always @(posedge sys_clk)begin
        if(!local_rst_n || command_busy)fresh_rx<=0;
        else if(rx_start)fresh_rx<=1;
    end
    sdfm300_parser u_parser(
        .sys_clk(sys_clk),.rst_sys_n(local_rst_n),.enable(!command_busy),
        .byte_data(rx_data),.byte_valid(rx_valid && fresh_rx),.byte_start(rx_start),.byte_error(rx_error|rx_parity),
        .timestamp_now(timestamp_now),.time_sync_valid(time_sync_valid),.gap_ticks(gap_ticks),
        .frame_pulse(frame_event),.distance_pulse(distance_event),.checksum_pulse(checksum_event),
        .invalid_pulse(invalid_event),.format_pulse(format_event),.timeout_pulse(timeout_event),
        .distance_mm(parsed_distance),.frame_timestamp(parsed_timestamp),.frame_sync(parsed_sync));
    // The vendor supplies NO UART command ACK format. Require a silent
    // window after STOP, and consume the first new checksummed 5C frame as
    // evidence of START. Only subsequent valid distances can be published.
    wire rx_activity=rx_start || rx_busy || rx_valid || rx_error || rx_parity;
    wire malformed=format_event || checksum_event || timeout_event;
    wire silent=quiet_count>=QUIET_TICKS && !rx_activity && !frame_event && !malformed;
    wire offline_event=(running || state==WAIT_FRAME) && !frame_event &&
        (offline_count>=timeout_ticks-1 || offline_count>=SYS_CLK_HZ-1);
    wire safety_stop=host_expired || host_stop ||
        (disable_rx && ranging) || offline_event;
    wire unexpected=state==IDLE_STOPPED && (frame_event || malformed);
    wire retry_due=(state==STOP_WAIT || (state==IDLE_STOPPED && boot_guard)) && delay_ticks==0;
    wire exhausted=retry_due && retries==STOP_ATTEMPTS-1 && !silent;
    wire auto_stop=(state==STOP_PENDING && delay_ticks==0) ||
        (retry_due && retries<STOP_ATTEMPTS-1 && (!silent || boot_guard));
    wire launch_stop=stop_command || (auto_stop && !start_command && !baud_change);
    wire publish=running && enabled && !host_command && !safety_stop && !disable_rx && !clear_fifo;
    wire distance_sample=publish && distance_event;
    always @(posedge sys_clk) begin
        if(!local_rst_n) begin
            state<=STOP_PENDING;boot_guard<=1;delay_ticks<=BOOT_STOP_TICKS-1;
            quiet_count<=0;host_age<=0;tx_age<=0;retries<=0;last_error<=0;
            stop_pending<=0;bad_rx<=0;recovered<=0;start_count<=0;stop_count<=0;
            command_busy<=0;command_sent<=0;command_start<=0;command_index<=0;tx_command_count<=0;
        end else begin
            if(!ranging || host_kick)host_age<=0;
            else if(!host_expired)host_age<=host_age+1'b1;
            if(command_busy || rx_activity)quiet_count<=0;
            else if(quiet_count<QUIET_TICKS)quiet_count<=quiet_count+1'b1;
            if(delay_ticks!=0)delay_ticks<=delay_ticks-1'b1;
            if(malformed)bad_rx<=1;
            if((running || state==WAIT_FRAME) && malformed)last_error<=BAD_FRAME;
            if(state==WAIT_FRAME && frame_event)state<=RUNNING;
            if(state==STOP_WAIT && silent)state<=IDLE_STOPPED;
            if(retry_due && retries==STOP_ATTEMPTS-1)begin
                boot_guard<=0;
                if(exhausted)begin state<=ERROR_STOP;last_error<=(bad_rx || malformed) ? STOP_BAD_RX : STOP_TIMEOUT;end
            end
            // After a failed burst, rearm only on a later return of activity
            // after silence, not indefinitely on a continuously talking wire.
            if(state!=ERROR_STOP)recovered<=0;
            else if(silent)recovered<=1;
            if((state==ERROR_STOP && recovered && rx_activity) || unexpected || baud_change)begin
                state<=STOP_PENDING;delay_ticks<=baud_change ? BOOT_STOP_TICKS-1 : 0;
                retries<=0;stop_pending<=0;
            end
            if(start_command || launch_stop)begin
                command_busy<=1;command_sent<=0;command_start<=start_command;
                command_index<=0;tx_age<=0;stop_pending<=0;
                if(!retry_due || host_command)bad_rx<=0;
                state<=start_command ? START_TX : STOP_TX;
                if(start_command)boot_guard<=0;
                if(host_command)retries<=0;
                else if(retry_due)retries<=retries+1'b1;
            end else if(command_busy)begin
                tx_age<=tx_age+1'b1;
                if(tx_valid && tx_ready)command_index<=command_index+1'b1;
                if(sent || tx_fail)begin
                    command_busy<=0;command_sent<=sent;delay_ticks<=BOOT_STOP_TICKS-1;
                    if(sent)begin
                        tx_command_count<=tx_command_count+1'b1;
                        if(command_start)start_count<=start_count+1'b1;
                        else stop_count<=stop_count+1'b1;
                    end
                    state<=command_start ? WAIT_FRAME : STOP_WAIT;
                    if(tx_fail)begin
                        last_error<=command_start ? START_SEND_FAIL : STOP_SEND_FAIL;
                        if(command_start || retries<STOP_ATTEMPTS-1)begin
                            state<=STOP_PENDING;
                            if(!command_start)retries<=retries+1'b1;
                        end else state<=ERROR_STOP;
                    end
                    if(stop_pending)begin state<=STOP_PENDING;delay_ticks<=0;stop_pending<=0;retries<=0;end
                end
            end
            // Never truncate a START on the wire. Finish it, then issue STOP.
            if(safety_stop && !stop_command)begin
                if(host_expired || (host_stop && ranging))last_error<=HOST_LOST;
                else if(offline_event)last_error<=running ? LINK_LOST : START_TIMEOUT;
                if(command_busy && !sent && !tx_fail)stop_pending<=1;
                else if(!launch_stop)begin state<=STOP_PENDING;delay_ticks<=0;retries<=0;end
            end
        end
    end
    reg [1:0] pack_beat;
    reg pack_valid;
    reg [31:0] pack_distance, pack_flags;
    reg [63:0] pack_timestamp;
    wire fifo_ready,fifo_full,fifo_afull,fifo_stall;
    wire [31:0] fifo_level;
    assign monitor_online=online;
    assign monitor_errors=errors;
    assign monitor_drop_count=drops;
    assign monitor_fifo_level=fifo_level;
    wire [31:0] pack_data=(pack_beat==0) ? 32'h00010001 :
        (pack_beat==1) ? {8'd4,`TLV_TYPE_U32,`TLV_TAG_DISTANCE_MM} : pack_distance;
    // An already presented TLV must finish even under backpressure. Drain
    // other old records locally so none can surface after a new START.
    reg in_record,discard;
    wire fifo_valid;
    assign m_valid=fifo_valid && (in_record || (!discard && running));
    wire pop_ready=m_valid ? m_ready : 1'b1;
    always @(posedge sys_clk)begin
        if(!local_rst_n || clear_fifo)begin in_record<=0;discard<=0;end
        else begin
            if(m_valid)in_record<=!(m_ready && m_last);
            if(!running)discard<=1;
            else if(!fifo_valid && !pack_valid)discard<=0;
        end
    end
    msg_stream_fifo #(.DEPTH(FIFO_DEPTH),.ALMOST_FULL_THRESHOLD(FIFO_DEPTH-3)) u_fifo(
        .clk(sys_clk),.rst_n(local_rst_n && !clear_fifo),
        .s_valid(pack_valid),.s_ready(fifo_ready),.s_data(pack_data),.s_keep(4'hf),
        .s_sof(pack_beat==0),.s_last(pack_beat==2),.s_source_id(`SRC_SDFM300),
        .s_msg_id(`MSG_SENSOR_TLV_RECORD),.s_timestamp(pack_timestamp),
        .s_cycle_id(`CYCLE_ID_NONE),.s_flags(pack_flags),
        .m_valid(fifo_valid),.m_ready(pop_ready),.m_data(m_data),.m_keep(m_keep),
        .m_sof(m_sof),.m_last(m_last),.m_source_id(m_source_id),.m_msg_id(m_msg_id),
        .m_timestamp(m_timestamp),.m_cycle_id(m_cycle_id),.m_flags(m_flags),
        .full(fifo_full),.almost_full(fifo_afull),.level(fifo_level),.full_stall_pulse(fifo_stall));
    wire dropping=distance_sample && (pack_valid || fifo_level>FIFO_DEPTH-3 || discard);
    reg [31:0] error_events;
    always @* begin
        error_events=0;
        if((running || state==WAIT_FRAME) && checksum_event) error_events=error_events|`ERR_PROTOCOL_OR_CRC;
        if((running || state==WAIT_FRAME) && format_event) error_events=error_events|`ERR_DATA_FORMAT;
        if(publish && invalid_event) error_events=error_events|`ERR_DEVICE_REPORTED_ERROR;
        if(dropping) error_events=error_events|`ERR_FIFO_OVERFLOW;
        if(tx_fail || exhausted || host_expired || (host_stop && ranging))error_events=error_events|`ERR_DEVICE_NOT_READY;
        if(exhausted && (bad_rx || malformed))error_events=error_events|`ERR_DATA_FORMAT;
        if((running && timeout_event) || offline_event || exhausted || tx_fail || host_expired) error_events=error_events|`ERR_TIMEOUT;
        if(cfg_valid && cfg_ready && cfg_write && cfg_error && cfg_error_code!=`SENSOR_CFG_BUSY) error_events=error_events|`ERR_CONFIG_RANGE;
    end
    integer integer_index;
    reg [31:0] write_mask;
    always @* begin
        write_mask=0;
        for(integer_index=0;integer_index<4;integer_index=integer_index+1)
            write_mask[integer_index*8+:8]={8{cfg_wstrb[integer_index]}};
    end

    reg known, writable, range_bad, busy_bad;
    integer k;
    always @* begin
        cfg_rdata=0; known=1; writable=0; range_bad=0; busy_bad=0;
        case(offset)
            `REG_OFS_ID_VERSION: cfg_rdata={`SRC_SDFM300,16'h0200};
            `REG_OFS_CONTROL: begin cfg_rdata={31'd0,enabled}; writable=1; end
            `REG_OFS_STATUS: begin
                cfg_rdata[`STATUS_BIT_ENABLED]=enabled;
                cfg_rdata[`STATUS_BIT_READY]=1;
                cfg_rdata[`STATUS_BIT_BUSY]=command_busy;
                cfg_rdata[`STATUS_BIT_ONLINE]=online;
                cfg_rdata[`STATUS_BIT_FIFO_AFULL]=fifo_afull;
                cfg_rdata[`STATUS_BIT_OVERFLOW]=errors[`ERR_BIT_FIFO_OVERFLOW];
                cfg_rdata[`STATUS_BIT_ERROR]=|errors;
                cfg_rdata[`STATUS_BIT_TIME_SYNC]=time_sync_valid;
            end
            `REG_OFS_ERROR: begin cfg_rdata=errors; writable=1; end
            `REG_SDFM300_BAUD: begin cfg_rdata=baud; writable=1; end
            `REG_SDFM300_LAST_DISTANCE_MM: cfg_rdata=last_distance;
            `REG_SDFM300_DISTANCE_VALID: cfg_rdata={31'd0,distance_valid};
            `REG_SDFM300_RX_FRAME_COUNT: cfg_rdata=frames;
            `REG_SDFM300_CHECKSUM_ERR_COUNT: cfg_rdata=checksums;
            `REG_SDFM300_INVALID_COUNT: cfg_rdata=invalids;
            `REG_SDFM300_FIFO_LEVEL: cfg_rdata=fifo_level;
            `REG_SDFM300_DROP_COUNT: cfg_rdata=drops;
            8'h3c: begin cfg_rdata=timeout_ticks; writable=1; end
            8'h40: cfg_rdata=timeouts;
            8'h48: begin cfg_rdata=gap_ticks; writable=1; end
            8'h5c: cfg_rdata=formats;
            `REG_SDFM300_DEVICE_COMMAND: writable=1;
            `REG_SDFM300_COMMAND_STATUS: cfg_rdata={29'd0,command_start,command_sent,command_busy};
            `REG_SDFM300_TX_COMMAND_COUNT: cfg_rdata=tx_command_count;
            // bit 4 (STOP ACK) is reserved low: silence is not an ACK.
            `REG_SDFM300_GUARD_STATUS: cfg_rdata={21'd0,state,boot_guard,state==IDLE_STOPPED,
                ranging,1'b0,init_done,distance_valid,running,enabled};
            `REG_SDFM300_LAST_ERROR: cfg_rdata={28'd0,last_error};
            `REG_SDFM300_STOP_RETRIES: cfg_rdata={28'd0,retries};
            `REG_SDFM300_START_COUNT: cfg_rdata=start_count;
            `REG_SDFM300_STOP_COUNT: cfg_rdata=stop_count;
            `REG_SDFM300_COMMAND_API: cfg_rdata=`SDFM300_COMMAND_API_VERSION;
            default: known=0;
        endcase
        merged=cfg_rdata;
        for(k=0;k<4;k=k+1) if(cfg_wstrb[k]) merged[k*8+:8]=cfg_wdata[k*8+:8];
        case(offset)
            `REG_OFS_CONTROL: begin
                range_bad=(merged & 32'hfffffff4)!=0;
                busy_bad=command_busy && cfg_wstrb[0] && cfg_wdata[1];
            end
            `REG_SDFM300_BAUD: begin
                range_bad=!(merged==9600 || merged==19200 || merged==38400 || merged==115200 ||
                    merged==230400 || merged==256000 || merged==460800) || merged>SYS_CLK_HZ/16;
                busy_bad=enabled || command_busy;
            end
            `REG_SDFM300_DEVICE_COMMAND: begin
                range_bad=cfg_wstrb!=4'hf ||
                    (cfg_wdata!=`SDFM300_COMMAND_STOP && cfg_wdata!=`SDFM300_COMMAND_START);
                busy_bad=command_busy || soft_reset || (cfg_wdata==`SDFM300_COMMAND_START &&
                    (!enabled || state!=IDLE_STOPPED || !silent || host_stop || (discard && fifo_valid)));
            end
            8'h3c,8'h48: range_bad=merged==0;
            default: ;
        endcase
        cfg_error_code=`SENSOR_CFG_OK;
        if(cfg_valid && selected) begin
            if(!known || cfg_addr[1:0]!=0) cfg_error_code=`SENSOR_CFG_BAD_ADDRESS;
            else if(cfg_write && !writable) cfg_error_code=`SENSOR_CFG_READ_ONLY;
            else if(cfg_write && range_bad) cfg_error_code=`SENSOR_CFG_RANGE;
            else if(cfg_write && busy_bad) cfg_error_code=`SENSOR_CFG_BUSY;
        end
        cfg_error=(cfg_error_code!=`SENSOR_CFG_OK);
    end
    always @(posedge sys_clk) begin
        if(!local_rst_n) begin
            enabled<=0; baud<=460800; timeout_ticks<=SYS_CLK_HZ; gap_ticks<=SYS_CLK_HZ/100;
            errors<=0; frames<=0; checksums<=0; invalids<=0; drops<=0; timeouts<=0; formats<=0;
            last_distance<=0; distance_valid<=0; online<=0;
            offline_count<=0; overflow_pending<=0;
            pack_beat<=0; pack_valid<=0; pack_distance<=0; pack_flags<=0; pack_timestamp<=0;
        end else begin
            errors<=errors|error_events;
            if(write_access) begin
                case(offset)
                    `REG_OFS_CONTROL: if(cfg_wstrb[0]) enabled<=cfg_wdata[0];
                    `REG_OFS_ERROR: errors<=(errors & ~(cfg_wdata & write_mask))|error_events;
                    `REG_SDFM300_BAUD: baud<=merged;
                    8'h3c: timeout_ticks<=merged;
                    8'h48: gap_ticks<=merged;
                    default: ;
                endcase
            end
            if(host_stop || host_expired || offline_event || (tx_fail && command_start))enabled<=0;
            if(!(running || state==WAIT_FRAME) || frame_event || host_command || safety_stop)offline_count<=0;
            else offline_count<=offline_count+1'b1;
            if(!publish)begin online<=0;distance_valid<=0;end
            else begin
                if(frame_event)online<=1;
                if(invalid_event || malformed)distance_valid<=0;
            end
            if((running && timeout_event) || offline_event || exhausted || tx_fail || host_expired)timeouts<=timeouts+1'b1;
            if(publish && frame_event)frames<=frames+1'b1;
            if((running || state==WAIT_FRAME) && checksum_event)checksums<=checksums+1'b1;
            if((running || state==WAIT_FRAME) && format_event)formats<=formats+1'b1;
            if(publish && invalid_event)invalids<=invalids+1'b1;
            if(pack_valid && fifo_ready) begin
                if(pack_beat==2) begin pack_valid<=0; pack_beat<=0; end
                else pack_beat<=pack_beat+1'b1;
            end
            if(clear_fifo) begin pack_valid<=0; pack_beat<=0; end
            if(distance_sample) begin
                last_distance<=parsed_distance; distance_valid<=1;
                if(dropping) begin drops<=drops+1'b1; overflow_pending<=1; end
                else begin
                    pack_valid<=1; pack_beat<=0; pack_distance<=parsed_distance;
                    pack_timestamp<=parsed_timestamp;
                    pack_flags<=32'd1 | (parsed_sync ? 32'd4 : 0) | (overflow_pending ? 32'd8 : 0);
                    overflow_pending<=0;
                end
            end
        end
    end
endmodule
