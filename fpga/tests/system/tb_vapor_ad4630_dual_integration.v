`timescale 1ns/1ps
module tb_vapor_ad4630_dual_integration #(parameter integer GPIF_TEST_HZ=50000000,FAST=0,SERIAL=0,NATIVE=0);
    reg CLK_FPGA_25MHZ=0;
    wire [31:0] FPGA_GPIF_DQ;
    wire [12:0] FPGA_GPIF_CTL;
    reg FPGA_GPIF_INTN=1;
    wire FPGA_GPIF_PCLK;
    wire CYUSB_RSTN;
    reg FPGA_RS232A_RXD=1;
    reg FPGA_RS485_RXD_L=1;
    reg FPGA_RS422_RXD_L=1;
    reg FPGA_UART_RXD_L=1;
    reg FPGA_RS232B_RXD=1;
    wire FPGA_RS232A_TXD;
    wire FPGA_RS485_TXD_L;
    wire FPGA_RS485_DERE_L;
    wire FPGA_RS422_TXD_L;
    wire FPGA_UART_TXD_L;

    wire FPGA_UART_EN_L;
    wire RS232_PHY_FORCEON;
    wire FPGA_RS232B_TXD;
    reg SYNC_IN=0;
    reg BMP390_INT=0;
    tri1 I2C_SCL;
    tri1 I2C_SDA;
    wire MOTOR_PUL;
    wire MOTOR_DIR;
    wire MOTOR_ENA;
    wire [1:0] dac_sclk;
    wire [1:0] dac_sync_n;
    wire [1:0] dac_sdin;
    wire [1:0] dac_rst_n;
    wire [1:0] dac_clr_n;
    wire [1:0] dac_ldac_n;
    reg [1:0] dac_sdo=0;
    wire ADC_AD4630_SDI;
    wire ADC_AD4630_RSTN;
    wire ADC_AD4630_CNV;
    wire ADC_AD4630_CSN;
    wire ADC_AD4630_SCK;
    wire ADC_AD4630_BUSY;
    wire [7:0] ADC_AD4630_SDO;
    wire ADC_ADC3660_DA5;
    wire ADC_ADC3660_DA6;
    wire ADC_ADC3660_DB5;
    wire ADC_ADC3660_DB6;
    wire ADC_ADC3660_DCLK;
    wire ADC_ADC3660_FCLK;
    wire ADC_ADC3660_DCLKIN;
    wire ADC_ADC3660_CLKP;
    wire ADC_ADC3660_CLKN;
    wire ADC_ADC3660_SEN;
    wire ADC_ADC3660_SCLK;
    wire ADC_ADC3660_RST;
    wire ADC_ADC3660_SYNC;
    wire ADC_ADC3660_SDIO;
    vapor_lidar_top #(.SIMULATION(1),.DUAL_AD4630(1),.GPIF_CLK_HZ(GPIF_TEST_HZ),.RAW0_MAX_SAMPLES(FAST?20480:512),.RAW1_MAX_SAMPLES(FAST?20480:4096)) dut(
        .HC2A_UART_RXD(1'b1),.CLK_FPGA_25MHZ(CLK_FPGA_25MHZ),
        .FPGA_GPIF_DQ(FPGA_GPIF_DQ),
        .FPGA_GPIF_CTL(FPGA_GPIF_CTL),
        .FPGA_GPIF_INTN(FPGA_GPIF_INTN),
        .FPGA_GPIF_PCLK(FPGA_GPIF_PCLK),
        .CYUSB_RSTN(CYUSB_RSTN),
        .FPGA_RS232A_RXD(FPGA_RS232A_RXD),
        .FPGA_RS485_RXD_L(FPGA_RS485_RXD_L),
        .FPGA_RS422_RXD_L(FPGA_RS422_RXD_L),
        .FPGA_UART_RXD_L(FPGA_UART_RXD_L),

        .LC_UART_RXD(2'b11),.LC_UART_TXD(),
        .FPGA_RS232B_RXD(FPGA_RS232B_RXD),
        .FPGA_RS232A_TXD(FPGA_RS232A_TXD),
        .FPGA_RS485_TXD_L(FPGA_RS485_TXD_L),
        .FPGA_RS485_DERE_L(FPGA_RS485_DERE_L),
        .FPGA_RS422_TXD_L(FPGA_RS422_TXD_L),
        .FPGA_UART_TXD_L(FPGA_UART_TXD_L),

        .FPGA_UART_EN_L(FPGA_UART_EN_L),
        .RS232_PHY_FORCEON(RS232_PHY_FORCEON),
        .FPGA_RS232B_TXD(FPGA_RS232B_TXD),
        .SYNC_IN(SYNC_IN),
        .BMP390_INT(BMP390_INT),
        .I2C_SCL(I2C_SCL),
        .I2C_SDA(I2C_SDA),
        .MOTOR_PUL(MOTOR_PUL),
        .MOTOR_DIR(MOTOR_DIR),
        .MOTOR_ENA(MOTOR_ENA),
        .dac_sclk(dac_sclk),
        .dac_sync_n(dac_sync_n),
        .dac_sdin(dac_sdin),
        .dac_rst_n(dac_rst_n),
        .dac_clr_n(dac_clr_n),
        .dac_ldac_n(dac_ldac_n),
        .dac_sdo(dac_sdo),
        .ADC_AD4630_SDI(ADC_AD4630_SDI),
        .ADC_AD4630_RSTN(ADC_AD4630_RSTN),
        .ADC_AD4630_CNV(ADC_AD4630_CNV),
        .ADC_AD4630_CSN(ADC_AD4630_CSN),
        .ADC_AD4630_SCK(ADC_AD4630_SCK),
        .ADC_AD4630_BUSY(ADC_AD4630_BUSY),
        .ADC_AD4630_SDO(ADC_AD4630_SDO),
        .ADC_ADC3660_DA5(ADC_ADC3660_DA5),
        .ADC_ADC3660_DA6(ADC_ADC3660_DA6),
        .ADC_ADC3660_DB5(ADC_ADC3660_DB5),
        .ADC_ADC3660_DB6(ADC_ADC3660_DB6),
        .ADC_ADC3660_DCLK(ADC_ADC3660_DCLK),
        .ADC_ADC3660_FCLK(ADC_ADC3660_FCLK),
        .ADC_ADC3660_DCLKIN(ADC_ADC3660_DCLKIN),
        .ADC_ADC3660_CLKP(ADC_ADC3660_CLKP),
        .ADC_ADC3660_CLKN(ADC_ADC3660_CLKN),
        .ADC_ADC3660_SEN(ADC_ADC3660_SEN),
        .ADC_ADC3660_SCLK(ADC_ADC3660_SCLK),
        .ADC_ADC3660_RST(ADC_ADC3660_RST),
        .ADC_ADC3660_SYNC(ADC_ADC3660_SYNC),
        .ADC_ADC3660_SDIO(ADC_ADC3660_SDIO)
    );
    // SIMULATION uses the input clock directly: 100 MHz is intentional.
    always #5 CLK_FPGA_25MHZ=~CLK_FPGA_25MHZ;
    wire configured0,configured1;wire [31:0] conversions,model_samples;
    ad4630_model model0(.rst_n(ADC_AD4630_RSTN),.cnv(ADC_AD4630_CNV),.cs_n(ADC_AD4630_CSN),.sck(ADC_AD4630_SCK),.sdi(ADC_AD4630_SDI),
        .stall_busy(1'b0),.busy(ADC_AD4630_BUSY),.sdo(ADC_AD4630_SDO),.conversions(conversions),.configured(configured0));
    assign configured1=configured0;
    assign {ADC_ADC3660_DA5,ADC_ADC3660_DA6,ADC_ADC3660_DB5,ADC_ADC3660_DB6,ADC_ADC3660_DCLK,ADC_ADC3660_FCLK}=6'd0;
    // Independent host command encoder; every control operation traverses pins,
    // RX FIFO, byte unpacker, VLP CRC parser, decoder and cfg arbitration.
    reg [31:0] commands[0:8191],host_payload[0:15],read_value=0;
    reg [7:0] command_bytes[0:127];
    integer available=0,input_word=0,command_sequence=0,responses=0;
    reg [15:0] expected_command[0:255];
    function [31:0] crc_byte;
        input [31:0] c;input [7:0] b;integer k;reg [31:0] temp;
        begin temp=c^b;for(k=0;k<8;k=k+1)temp=temp[0]?((temp>>1)^32'hedb88320):(temp>>1);crc_byte=temp;end
    endfunction
    task put_word;
        input integer a;input [31:0] d;
        begin command_bytes[a]=d[7:0];command_bytes[a+1]=d[15:8];command_bytes[a+2]=d[23:16];command_bytes[a+3]=d[31:24];end
    endtask
    task command;
        input [15:0] mid;input integer words;
        integer n,bytes,new_end;reg [31:0] c;
        begin
            @(negedge CLK_FPGA_25MHZ);command_sequence=command_sequence+1;expected_command[command_sequence]=mid;
            bytes=44+words*4;for(n=0;n<128;n=n+1)command_bytes[n]=0;
            put_word(0,32'h31504c56);put_word(4,32'h0a010001);put_word(8,bytes);put_word(12,command_sequence);
            put_word(16,{mid,16'h1});put_word(36,words*4);
            for(n=0;n<words;n=n+1)put_word(40+n*4,host_payload[n]);
            c=32'hffffffff;for(n=0;n<bytes-4;n=n+1)c=crc_byte(c,command_bytes[n]);put_word(bytes-4,~c);
            new_end=available+bytes/4;
            for(n=0;n<bytes/4;n=n+1)commands[available+n]={command_bytes[n*4+3],command_bytes[n*4+2],command_bytes[n*4+1],command_bytes[n*4]};
            available=new_end;
            wait(responses==command_sequence);@(negedge CLK_FPGA_25MHZ);
        end
    endtask
    task write_reg;
        input [31:0] a,d;input auto_commit;
        begin host_payload[0]=a;host_payload[1]=auto_commit?32'h10001:1;host_payload[2]=d;command(3,3);end
    endtask
    task read_reg;
        input [31:0] a;
        begin host_payload[0]=a;host_payload[1]=1;command(2,2);end
    endtask
    task acquisition;
        input [15:0] mid;
        begin host_payload[0]=32'h30000;host_payload[1]=0;host_payload[2]=0;host_payload[3]=0;command(mid,4);end
    endtask
    // Observe the real member output boundaries, then compare every byte and
    // metadata field after framing/arbiter/packetizer/CDC/physical GPIF.
    wire [3:0] sv={dut.dila_valid,dut.raw_valid},sr={dut.dila_ready,dut.raw_ready};
    wire [3:0] ss={dut.dila_sof,dut.raw_sof},sl={dut.dila_last,dut.raw_last};
    wire [127:0] sd={dut.dila_data,dut.raw_data},sf={dut.dila_flags,dut.raw_flags},sc={dut.dila_cycle_id,dut.raw_cycle_id};
    wire [255:0] st={dut.dila_timestamp,dut.raw_timestamp};
    reg [31:0] expected_data[0:262143],expected_flags[0:1023],expected_cycle[0:1023];
    reg [63:0] expected_time[0:1023],cycle_tick[0:127];
    integer beat_write[0:3],beat_read[0:3],frame_write[0:3],frame_read[0:3],building[0:3],frame_beats[0:1023];
    integer counts[0:3],partial_count[0:3],fragments[0:3],capture_count[0:1];
    reg [31:0] fragment_cycle[0:3];
    integer next_fragment[0:3],next_point[0:3],cycle_fragments[0:3],cycle_points[0:3];
    reg [31:0] stop_cycle[0:1];reg [3:0] stop_partial=0;
    reg [63:0] last_capture[0:1];reg [31:0] last_data0,last_data1;
    integer lane,slot,fi,k,adc0_pattern_index=0,adc1_pattern_index=-1;
    reg [63:0] physical_capture_tick[0:65535];
    // Compare the host's reconstructed RAW against captures before BRAM packing.
    reg [31:0] raw_expected[0:131071];
    integer raw_written[0:1],raw_read[0:1];
    integer physical_captures=0,physical_lookup;
    integer complete_scans[0:3];
    integer captured[0:127],h_received[0:1];
    integer stop_sequence=0;
    realtime last_cnv=0;
    always @(posedge ADC_AD4630_CNV)begin
        if(FAST && last_cnv!=0 && ($realtime-last_cnv<500.6508 || $realtime-last_cnv>500.653))$fatal(1,"CNV interval %t",$realtime-last_cnv);
        last_cnv=$realtime;
    end
    genvar d;
    generate for(d=0;d<2;d=d+1)begin:cadence
        realtime last_write=0;
        integer intervals=0;
        always @(posedge dac_sync_n[d])if(SERIAL && physical_captures>32 && !stop_sequence)begin
            if(last_write!=0)begin
                if($realtime-last_write<999.998 || $realtime-last_write>1000.002)
                    $fatal(1,"DAC%0d interval %t",d,$realtime-last_write);
                intervals=intervals+1;
            end
            last_write=$realtime;
        end
    end endgenerate
    always @(posedge ADC_AD4630_CNV)begin
        if(physical_captures>=65536)$fatal(1,"ADC oracle capacity");
        physical_capture_tick[physical_captures]=dut.timestamp_now-1;
        physical_captures=physical_captures+1;
    end
    function [31:0] ad4630_pattern;
        input integer index;
        begin case(index%8)
            0:ad4630_pattern=32'h00123456;1:ad4630_pattern=32'hfffedcba;
            2:ad4630_pattern=32'h007fffff;3:ad4630_pattern=32'hff800000;
            4:ad4630_pattern=1;5:ad4630_pattern=32'hffffffff;
            6:ad4630_pattern=32'h00555555;default:ad4630_pattern=32'hffaaaaaa;
        endcase end
    endfunction
    function [31:0] ad4630_ch1_pattern;
        input integer index;
        begin case(index%8)
            0:ad4630_ch1_pattern=32'hff876543;1:ad4630_ch1_pattern=32'h00234567;
            2:ad4630_ch1_pattern=32'hff800000;3:ad4630_ch1_pattern=32'h007fffff;
            4:ad4630_ch1_pattern=32'hffffffff;5:ad4630_ch1_pattern=1;
            6:ad4630_ch1_pattern=32'hffa5c39e;default:ad4630_ch1_pattern=32'h005a3c61;
        endcase end
    endfunction
    always @(posedge CLK_FPGA_25MHZ)if(dut.rst_adc_n)begin
        for(k=0;k<2;k=k+1)if(dut.wms_scan_start[k])begin
            if(dut.wms_cycle_id[k*32+:32]>=64)$fatal(1,"cycle oracle capacity");
            cycle_tick[k*64+dut.wms_cycle_id[k*32+:32]]=dut.timestamp_now;
        end
        for(k=0;k<2;k=k+1)if(dut.stop_flush[k])stop_cycle[k]=dut.wms_cycle_id[k*32+:32];
        if(dut.raw0_valid&&dut.raw0_ready)begin
            if(dut.raw0_data!==ad4630_pattern(adc0_pattern_index))$fatal(1,"ADC0 pin data order index=%d got=%h",adc0_pattern_index,dut.raw0_data);
            adc0_pattern_index=adc0_pattern_index+1;
            if(capture_count[0]>0 && (dut.raw0_capture_timestamp-last_capture[0]!=(FAST?50:100) && (!FAST || dut.raw0_capture_timestamp-last_capture[0]!=51)))$fatal(1,"ADC0 sample spacing");
            if(dut.raw0_capture_phase_valid && dut.raw0_cycle_timestamp!==cycle_tick[dut.raw0_capture_cycle_id])$fatal(1,"ADC0 cycle tag");
            if(FAST && dut.raw0_capture_phase_valid)begin
                captured[dut.raw0_capture_cycle_id]=captured[dut.raw0_capture_cycle_id]+1;
                raw_expected[0+raw_written[0]]=dut.raw0_data;
                raw_written[0]=raw_written[0]+1;
            end
            capture_count[0]=capture_count[0]+1;last_capture[0]=dut.raw0_capture_timestamp;
        end
        if(dut.raw1_valid&&dut.raw1_ready)begin
            // START writes ADC0 and ADC1 on distinct bus cycles. CH1 may
            // join after the first shared conversion, so match its CNV tag.
            // Captures are ordered; find the matching tag without rescanning history.
            physical_lookup=adc1_pattern_index;adc1_pattern_index=-1;
            for(physical_lookup=physical_lookup+1;physical_lookup<physical_captures;physical_lookup=physical_lookup+1)
                if(physical_capture_tick[physical_lookup]===dut.raw1_capture_timestamp)adc1_pattern_index=physical_lookup;
            if(adc1_pattern_index<0)$fatal(1,"ADC1 unknown physical capture");
            if(dut.raw1_data!==ad4630_ch1_pattern(adc1_pattern_index))$fatal(1,"ADC1 independent pin data index=%d got=%h",adc1_pattern_index,dut.raw1_data);
            if(capture_count[1]>0 && (dut.raw1_capture_timestamp-last_capture[1]!=(FAST?50:100) && (!FAST || dut.raw1_capture_timestamp-last_capture[1]!=51)))$fatal(1,"ADC1 sample spacing");
            if(dut.raw1_capture_phase_valid && dut.raw1_cycle_timestamp!==cycle_tick[64+dut.raw1_capture_cycle_id])$fatal(1,"ADC1 cycle tag");
            if(FAST && dut.raw1_capture_phase_valid)begin
                captured[64+dut.raw1_capture_cycle_id]=captured[64+dut.raw1_capture_cycle_id]+1;
                raw_expected[65536+raw_written[1]]=dut.raw1_data;
                raw_written[1]=raw_written[1]+1;
            end
            capture_count[1]=capture_count[1]+1;last_capture[1]=dut.raw1_capture_timestamp;last_data1=dut.raw1_data;
        end
        for(k=0;k<4;k=k+1)if(sv[k]&&sr[k])begin
            slot=k*65536+(beat_write[k]%65536);fi=k*256+(frame_write[k]%256);
            if(beat_write[k]-beat_read[k]>=65536 || frame_write[k]-frame_read[k]>=256)$fatal(1,"oracle queue full");
            expected_data[slot]=sd[k*32+:32];
            if(ss[k])begin
                if(building[k]!=0)$fatal(1,"nested source frame");
                expected_flags[fi]=sf[k*32+:32];expected_cycle[fi]=sc[k*32+:32];expected_time[fi]=st[k*64+:64];
                if(sc[k*32+:32]==0 || st[k*64+:64]!==cycle_tick[(k%2)*64+sc[k*32+:32]])$fatal(1,"source cycle/time lane=%d cycle=%d",k,sc[k*32+:32]);
            end
            beat_write[k]=beat_write[k]+1;building[k]=building[k]+1;
            if(sl[k])begin frame_beats[fi]=building[k];building[k]=0;frame_write[k]=frame_write[k]+1;end
        end
    end
    // FX3 finite-buffer model: two PCLK pipeline edges then max 7 ns DQ,
    // flag pipeline then max 8 ns pin delay. Sample actual forwarded PCLK.
    reg [31:0] slave_data=0,pending_data;
    reg [3:0] ready_pipe=0,partial_pipe=0;reg [2:0] rx_pipe=0;
    reg host_stall=0;integer space=256,cooldown=0,tick=0,read_delay=0,stalled_ticks=0;
    reg [7:0] frame[0:8300];integer byte_count=0,frame_count=0,i,total,payload,seq,words,frag_count,frag_index,frag_first,frag_points;
    reg [31:0] crc;reg stop_completed=0;
    time last_pclk=0;
    assign FPGA_GPIF_CTL[4]=ready_pipe[3];assign FPGA_GPIF_CTL[6]=partial_pipe[3];
    assign FPGA_GPIF_CTL[5]=rx_pipe[2];assign FPGA_GPIF_CTL[8]=rx_pipe[2];
    assign FPGA_GPIF_DQ=!FPGA_GPIF_CTL[2]?slave_data:32'bz;
    function [31:0] word_at;
        input integer offset;begin word_at={frame[offset+3],frame[offset+2],frame[offset+1],frame[offset]};end
    endfunction
    task check_frame;begin
        frame_count=frame_count+1;total=word_at(8);payload=word_at(36);seq=word_at(12);
        if(word_at(0)!==32'h31504c56 || frame[4]!=1 || frame[7]!=10 || total!=44+payload || (total+3)/4*4!=byte_count)$fatal(1,"VLP header/length");
        crc=32'hffffffff;for(i=0;i<total-4;i=i+1)crc=crc_byte(crc,frame[i]);
        if((crc^32'hffffffff)!==word_at(total-4))$fatal(1,"VLP CRC frame=%d",frame_count);
        for(i=total;i<byte_count;i=i+1)if(frame[i]!=0)$fatal(1,"VLP padding");
        if(frame[6]==2)begin
            if(seq!=responses+1 || {frame[19],frame[18]}!=expected_command[seq] || {frame[17],frame[16]}!=1 || word_at(40)!=0)$fatal(1,"command response seq=%d mid=%h status=%d",seq,word_at(16),word_at(40));
            if(expected_command[seq]==1)begin
                if(payload!=28 || word_at(64)!=='h7f)$fatal(1,"dual native capability");
            end else if(expected_command[seq]==2)begin if(payload!=16)$fatal(1,"READ response length");read_value=word_at(52);end
            else if(payload!=4)$fatal(1,"action/write response length");
            if(seq==stop_sequence)begin
                if(dut.wms_running!=0 || dut.channel_idle!=3 || dut.action_busy)$fatal(1,"STOP responded before complete");
                stop_completed=1;
            end
            responses=responses+1;
        end else if(frame[6]==16 && ({frame[19],frame[18]}==16'h1000 || {frame[19],frame[18]}==16'h1001))begin
            case({frame[17],frame[16]})16'h20:lane=0;16'h21:lane=1;16'h30:lane=2;16'h31:lane=3;default:$fatal(1,"bulk source");endcase
            fi=lane*256+(frame_read[lane]%256);
            if(frame_read[lane]>=frame_write[lane])$fatal(1,"GPIF bulk without source frame");
            if(word_at(20)!==expected_flags[fi] || word_at(32)!==expected_cycle[fi] || {word_at(28),word_at(24)}!==expected_time[fi])$fatal(1,"GPIF cycle/time/flags lane=%d",lane);
            if(payload!=frame_beats[fi]*4)$fatal(1,"bulk payload length");
            for(i=0;i<frame_beats[fi];i=i+1)begin
                slot=lane*65536+(beat_read[lane]%65536);
                if(word_at(40+i*4)!==expected_data[slot])$fatal(1,"bulk data lane=%d word=%d",lane,i);
                beat_read[lane]=beat_read[lane]+1;
            end
            if(lane<2)begin
                if((word_at(40)>>16)!=24 || word_at(52)!=0)$fatal(1,"AD4630 RAW width/format");
                if(word_at(44)!==(FAST?1997395:1000000))$fatal(1,"RAW actual rate");
                if(frame[40]==1)begin
                    if(payload!=20+word_at(48)*4)$fatal(1,"RAW1 size");
                    frag_count=1;frag_index=0;frag_first=0;frag_points=word_at(48);
                end
                else if(frame[40]==2)begin
                    frag_count=word_at(56)>>16;
                    frag_index=word_at(56)&65535;frag_first=word_at(60);frag_points=word_at(64);
                    if(payload!=32+word_at(64)*4 || frag_count<2 || word_at(60)+word_at(64)>word_at(48))$fatal(1,"RAW2 fragment");
                    fragments[lane]=fragments[lane]+1;
                end else $fatal(1,"RAW schema");
                if(FAST)for(i=0;i<frag_points;i=i+1)begin
                    if(raw_read[lane]>=raw_written[lane] || word_at((frame[40]==2?72:60)+4*i)!==raw_expected[lane*65536+raw_read[lane]])
                        $fatal(1,"RAW payload lane=%d sample=%d",lane,raw_read[lane]);
                    raw_read[lane]=raw_read[lane]+1;
                end
            end else begin
                frag_count=word_at(52)>>16;
                frag_index=word_at(52)&65535;frag_first=word_at(56);frag_points=word_at(60);
                if(word_at(40)!=2 || word_at(44)!=(NATIVE?1997395:FAST?99869:100000) || word_at(64)!=8 || payload!=32+word_at(60)*8 || word_at(60)>(NATIVE?256:17))$fatal(1,"DILA schema/fragment");
                if(NATIVE)h_received[lane-2]=h_received[lane-2]+frag_points;
                if(frag_count>1)fragments[lane]=fragments[lane]+1;
            end
            if(word_at(32)!=fragment_cycle[lane])begin
                if(next_fragment[lane]!=cycle_fragments[lane])$fatal(1,"incomplete previous fragment sequence");
                fragment_cycle[lane]=word_at(32);next_fragment[lane]=0;next_point[lane]=0;
                cycle_fragments[lane]=frag_count;cycle_points[lane]=word_at(48);
                if(SERIAL)begin
                    $display("SCAN lane=%0d cycle=%0d points=%0d flags=%h",lane,word_at(32),word_at(48),word_at(20));
                    if(NATIVE && (word_at(48)!==captured[(lane%2)*64+word_at(32)] ||
                       (word_at(32)!=stop_cycle[lane%2] && (word_at(20)&'h28)!=0)))$fatal(1,"native cycle mismatch");
                    if((lane<2 || NATIVE ? (word_at(48)==19973 || word_at(48)==19974) : (word_at(48)==998 || word_at(48)==999)))complete_scans[lane]=complete_scans[lane]+1;
                end
            end
            if(frag_index!=next_fragment[lane] || frag_first!=next_point[lane] || frag_count!=cycle_fragments[lane] || word_at(48)!=cycle_points[lane])$fatal(1,"fragment ordering/total lane=%d",lane);
            next_fragment[lane]=next_fragment[lane]+1;next_point[lane]=next_point[lane]+frag_points;
            if(next_fragment[lane]==frag_count && next_point[lane]!=cycle_points[lane])$fatal(1,"fragment sample total");
            if((word_at(20)&32'h20)!=0)partial_count[lane]=partial_count[lane]+1;
            if(word_at(32)==stop_cycle[lane%2] && (word_at(20)&32'h20)!=0)stop_partial[lane]=1;
            frame_read[lane]=frame_read[lane]+1;counts[lane]=counts[lane]+1;
        end
        byte_count=0;
    end endtask
    always @(posedge FPGA_GPIF_PCLK)if(CYUSB_RSTN)begin
        if(last_pclk!=0 && $time-last_pclk!=1000000000/GPIF_TEST_HZ)$fatal(1,"actual PCLK period mismatch");
        last_pclk=$time;
        tick=tick+1;
        if(!FPGA_GPIF_CTL[1]&&!FPGA_GPIF_CTL[3])$fatal(1,"GPIF collision");
        if(!FPGA_GPIF_CTL[0]&&!FPGA_GPIF_CTL[1])begin
            if(space==0 || cooldown!=0 || !FPGA_GPIF_CTL[2])$fatal(1,"FX3 write full/direction");
            for(i=0;i<4;i=i+1)frame[byte_count+i]=FPGA_GPIF_DQ>>(i*8);
            byte_count=byte_count+4;space=space-1;
            if(!FPGA_GPIF_CTL[7])begin check_frame;space=0;cooldown=5;end
        end
        if(!FPGA_GPIF_CTL[0]&&!FPGA_GPIF_CTL[3])begin
            if(input_word>=available || read_delay!=0 || FPGA_GPIF_CTL[2])$fatal(1,"FX3 read empty/direction");
            pending_data=commands[input_word];input_word=input_word+1;read_delay=3;
        end
        if(read_delay!=0)begin read_delay=read_delay-1;if(read_delay==0)slave_data<=#7 pending_data;end
        if(cooldown!=0)begin cooldown=cooldown-1;if(cooldown==0&&!host_stall)space=256;end
        else if(!host_stall&&tick%397==0)space=256;
        if(space==0)stalled_ticks=stalled_ticks+1;
        ready_pipe<=#8 {ready_pipe[2:0],space>0&&cooldown==0};partial_pipe<=#8 {partial_pipe[2:0],space>8&&cooldown==0};
        rx_pipe<=#8 {rx_pipe[1:0],input_word<available};
    end
    integer n,polls;
    initial begin
        for(n=0;n<4;n=n+1)begin
            complete_scans[n]=0;counts[n]=0;partial_count[n]=0;fragments[n]=0;beat_write[n]=0;beat_read[n]=0;frame_write[n]=0;frame_read[n]=0;building[n]=0;
            fragment_cycle[n]=32'hffffffff;next_fragment[n]=0;next_point[n]=0;cycle_fragments[n]=0;cycle_points[n]=0;
        end
        for(n=0;n<2;n=n+1)begin raw_written[n]=0;raw_read[n]=0;capture_count[n]=0;last_capture[n]=0;stop_cycle[n]=32'hffffffff;end
        for(n=0;n<128;n=n+1)begin cycle_tick[n]=0;captured[n]=0;end
        h_received[0]=0;h_received[1]=0;
        wait(CYUSB_RSTN);repeat(50)@(negedge CLK_FPGA_25MHZ);
        if(NATIVE)command(1,0);
        // Admit periodic P2 status as this test now runs beyond 10 ms.
        write_reg(32'h002c,2,0);write_reg(32'h0030,32'h00030000,0);write_reg(32'h0050,3,0);
        write_reg(32'h403c,1,0);write_reg(32'h413c,1,0);
        if(FAST)begin
            wait(configured0);repeat(100)@(negedge CLK_FPGA_25MHZ);
            write_reg(32'h4010,2000000,0);write_reg(32'h4004,4,0);
            read_reg(32'h4114);if(read_value!==1997395)$fatal(1,"shared ADC rate");
            for(n=0;n<2;n=n+1)begin
                write_reg(32'h3024+n*256,SERIAL?24600000:22222223,0);write_reg(32'h3004+n*256,5,0);
                write_reg(32'h201c+n*256,20000000,0);write_reg(32'h2028+n*256,SERIAL?1000000:884956,1);
                read_reg(32'h202c+n*256);if(read_value!==(SERIAL?1000000:884955))$fatal(1,"dual WMS rate");
            end
        end else begin
            write_reg(32'h2010,1000000,1);write_reg(32'h2110,2000000,1);
        end
        write_reg(32'h501c,NATIVE?0:100000,0);write_reg(32'h511c,NATIVE?0:100000,0);
        write_reg(32'h5040,NATIVE?256:17,0);write_reg(32'h5140,NATIVE?256:17,0);
        write_reg(32'h5020,FAST?3:7,1);write_reg(32'h5120,FAST?3:7,1);
        polls=0;read_reg(32'h4108);
        while(!read_value[1])begin #10000;read_reg(32'h4108);polls=polls+1;if(polls>50)$fatal(1,"AD4630 dual init");end
        read_reg(32'h4008);if(!read_value[1]||!configured0||!configured1)$fatal(1,"pin-model initialization");
        acquisition(6);$display("ADC_TOP_START_PASS time=%t",$time);
        wait(counts[0]>0&&counts[1]>0&&counts[2]>0&&counts[3]>0);
        $display("ADC_TOP_FIRST_FRAMES_PASS time=%t",$time);
        if(FAST)begin
            // Three 100 Hz scans at 2:1, plus a STOP-terminated partial scan.
            if(SERIAL) #21500000;else #1500000;
            stop_sequence=command_sequence+1;acquisition(7);
            wait(stop_completed);repeat(50000)@(negedge CLK_FPGA_25MHZ);
            for(n=0;n<4;n=n+1)begin
                if(SERIAL && complete_scans[n]!=3)$fatal(1,"full scans lane=%d n=%d",n,complete_scans[n]);
                if(fragments[n]==0 || frame_read[n]!=frame_write[n] || beat_read[n]!=beat_write[n] ||
                   next_fragment[n]!=cycle_fragments[n])$fatal(1,"fast incomplete lane %d",n);
            end
            for(n=0;n<2;n=n+1)begin
                if(NATIVE && h_received[n]!=raw_written[n])$fatal(1,"native point loss");
                if(raw_read[n]!=raw_written[n] || raw_read[n]<19973)$fatal(1,"RAW lost samples");
                read_reg('h5024+n*256);if(read_value!=='h40104)$fatal(1,"fast LPF profile");
                read_reg('h3028+n*256);if(read_value<(SERIAL?10000:8800))$fatal(1,"DAC inactive %d",read_value);
                $display("DAC_WRITES lane=%d n=%d",n,read_value);
                read_reg('h2044+n*256);if(read_value!==0)$fatal(1,"fast DAC overrun");
            end
            if(SERIAL)begin
                if(cadence[0].intervals<30000 || cadence[1].intervals<30000)$fatal(1,"missing DAC intervals");
                $display("DUAL_CADENCE_PASS CNV=500.652ns DAC=1000ns intervals=%d/%d",cadence[0].intervals,cadence[1].intervals);
            end
            $display("RAW_SAMPLE_MATCH %d/%d LPF ON",raw_read[0],raw_read[1]);
            if(stop_partial!==15 || capture_count[0]<19973 || capture_count[1]<19973)$fatal(1,"fast STOP or capture count");
            read_reg(32'h701c);if(read_value!==0 || dut.protocol_errors!==0 || dut.crc_errors!==0)$fatal(1,"fast stream errors %d",read_value);
            $display("FAST_SYSTEM_PASS ADC=%d/%d RAW=%d/%d DLIA=%d/%d production_drops=0 CRC STOP",capture_count[0],capture_count[1],counts[0],counts[1],counts[2],counts[3]);$finish;
        end
        // The original stall must no longer exhaust either cycle queue.
        // RAW0 still truncates each 1000-point scan to the test's 512-point limit.
        host_stall=1;#6400000;
        if(dut.raw0_cycle_drops!==0 || dut.raw1_cycle_drops!==0 || dut.raw1_drop_count!==0)
            $fatal(1,"short GPIF stall dropped a scan");
        // Keep the sink blocked until the faster RAW1 queue really fills.
        #2600000;host_stall=0;#2850000;
        stop_sequence=command_sequence+1;acquisition(7);
        wait(stop_completed);repeat(50000)@(negedge CLK_FPGA_25MHZ);
        for(n=0;n<4;n=n+1)begin
            if(counts[n]<2 || partial_count[n]==0 || frame_read[n]!=frame_write[n] || beat_read[n]!=beat_write[n] || next_fragment[n]!=cycle_fragments[n])$fatal(1,"incomplete lane=%d frames=%d partial=%d pending=%d",n,counts[n],partial_count[n],frame_write[n]-frame_read[n]);
        end
        if(fragments[2]==0||fragments[3]==0||stalled_ticks==0||dut.raw0_drop_count==0||dut.raw1_drop_count==0)$fatal(1,"missing fragmentation/pressure coverage dlia=%0d/%0d stalled=%0d raw_drop=%0d/%0d",fragments[2],fragments[3],stalled_ticks,dut.raw0_drop_count,dut.raw1_drop_count);
        if(stop_partial!=15)$fatal(1,"STOP final cycle partial missing lanes=%b cycles=%d/%d",stop_partial,stop_cycle[0],stop_cycle[1]);
        // Read through the command path after STOP, when both RAW counts are stable.
        read_reg(32'h7054);if(read_value!==dut.raw0_drop_count)$fatal(1,"RAW0 framer drops");
        read_reg(32'h7058);if(read_value!==dut.raw1_drop_count)$fatal(1,"RAW1 framer drops");
        read_reg(32'h7048);if(read_value!==dut.gate_drop_total)$fatal(1,"gate drops");
        read_reg(32'h704c);if(read_value!==dut.forced_clear_count)$fatal(1,"forced clears");
        read_reg(32'h7050);if(read_value!==dut.packet_errors)$fatal(1,"packetizer errors");
        read_reg(32'h705c);if(read_value!==dut.device_drop_total)$fatal(1,"device drops");
        read_reg(32'h7060);if(read_value!==32'h10001)$fatal(1,"diagnostic API");
        read_reg(32'h7068);if(read_value!==0)$fatal(1,"unexpected P1 drop");
        read_reg(32'h707c);if(read_value!==dut.raw1_cycle_drops || !read_value)$fatal(1,"RAW1 cycle drops");
        read_reg(32'h7080);if(!read_value)$fatal(1,"missing snapshot");
        read_reg(32'h70f8);if(read_value!==dut.raw_snapshot[31:0])$fatal(1,"snapshot end");
        read_reg(32'h708c);if(read_value[2:1]!==2'b01 || read_value[27:16]<2047)$fatal(1,"no GPIF blockage %h",read_value);
        read_reg(32'h70b0);if(read_value<200000)$fatal(1,"FLAG A wait %d",read_value);
        $display("RAW snapshot low=%0d high=%0d other=%0d ticks=%0d",read_value,dut.raw_snapshot[416+:32],dut.raw_snapshot[320+:32],dut.raw_snapshot[256+:32]);
        read_reg(32'h4024);if(read_value!==0)$fatal(1,"unexpected ADC0 front-end drops %0d",read_value);
        read_reg(32'h4124);if(read_value!==0)$fatal(1,"unexpected ADC1 front-end drops %0d",read_value);
        read_reg(32'h701c);
        $display("STREAM drops RAW=%0d/%0d gate=%0d device=%0d forced=%0d format=%0d total=%0d",
            dut.raw0_drop_count,dut.raw1_drop_count,dut.gate_drop_total,dut.device_drop_total,
            dut.forced_clear_count,dut.packet_errors,dut.total_drops);
        if(read_value!==dut.raw0_drop_count+dut.raw1_drop_count || read_value!==dut.total_drops)
            $fatal(1,"unexpected non-RAW drops under host stall: displayed=%0d total=%0d",read_value,dut.total_drops);
        if(dut.protocol_errors!=0||dut.crc_errors!=0||dut.packet_errors!=0)$fatal(1,"protocol errors");
        $display("tb_vapor_ad4630_dual_integration_PASS GPIF_HZ=%d SYS_HZ=100000000 DQ_MAX_NS=7 FLAG_MAX_NS=8 responses=%d frames=%d RAW=%d/%d DILA=%d/%d partial=%d/%d/%d/%d capture=%d/%d CRC_all STOP_idle pin_models pressure",GPIF_TEST_HZ,responses,frame_count,counts[0],counts[1],counts[2],counts[3],partial_count[0],partial_count[1],partial_count[2],partial_count[3],capture_count[0],capture_count[1]);$finish;
    end
    initial begin #(SERIAL?44000000:24000000);$fatal(1,"ADC top timeout resp=%d seq=%d frames=%d counts=%d/%d/%d/%d state=%d",responses,command_sequence,frame_count,counts[0],counts[1],counts[2],counts[3],dut.u_actions.state);end
endmodule
