`timescale 1ns/1ps
module tb_epsilon_downlink;
    reg clk=0;always #250 clk=~clk;
    reg rst=0,rx=1;
    reg [63:0] ticks=0;always @(posedge clk)ticks<=ticks+1;
    wire cv,cw,cr,ce,tx,correction_tx;
    reg observe_secondary=0;wire observed_tx=observe_secondary ? correction_tx : tx;wire [31:0] ca,cd,rd;wire [3:0] strobe;
    reg [31:0] value;integer i,n,base,tx_count=0;
    reg [7:0] sample,wire_bytes[0:4095],rtcm[0:1028],main_expected[0:1068];
    reg [31:0] word_value;
    modbus_cfg_bfm bus(.clk(clk),.rst_n(rst),.cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(strobe),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce));
    epsilon_rs232 #(.SYS_CLK_HZ(2000000),.RECOVERY_ENABLE(0)) dut(
        .sys_clk(clk),.rst_sys_n(rst),.uart_rxd(rx),.uart_txd(tx),.correction_txd(correction_tx),
        .timestamp_now(ticks),.time_sync_valid(1'b0),.time_sync_seq(32'd1),.sync_event_pulse(1'b0),
        .cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(strobe),.cfg_ready(cr),.cfg_rdata(rd),.cfg_error(ce),.m_ready(1'b1));
    initial forever begin
        @(negedge observed_tx);#15000;
        for(n=0;n<8;n=n+1)begin sample[n]=observed_tx;#10000;end
        if(observed_tx!==1)$fatal(1,"EPSILON truncated stop");
        wire_bytes[tx_count]=sample;tx_count=tx_count+1;#2500;
    end
    task send_byte;
        input [7:0] byte_value;integer b;
        begin rx=0;#10000;for(b=0;b<8;b=b+1)begin rx=byte_value[b];#10000;end rx=1;#10000;end
    endtask
    task wait_done;
        begin value=32'h10000;while(value[16])bus.read32('h624c,value);end
    endtask
    task stage_ascii;
        input [255:0] line;
        input integer count;
        integer k,b;
        reg [31:0] word_data;
        begin
            bus.write32('h6244,count);
            for(k=0;k<count;k=k+4)begin
                word_data=0;
                for(b=0;b<4 && k+b<count;b=b+1)
                    word_data[b*8+:8]=line[(count-1-k-b)*8+:8];
                bus.write32('h6268,word_data);
            end
        end
    endtask
    task send_ascii_reply;
        input [255:0] line;
        input integer count;
        integer k;
        begin
            for(k=0;k<count;k=k+1)send_byte(line[(count-1-k)*8+:8]);
        end
    endtask
    task check_ascii_reply;
        input [255:0] line;
        input integer count;
        integer k;
        begin
            wait_done;if(value!==32'h20000)$fatal(1,"ASCII reply status %h",value);
            bus.read32('h625c,value);if(value!==count)$fatal(1,"ASCII length %d expected %d",value,count);
            for(k=0;k<count;k=k+1)begin
                if(k%4==0)begin bus.write32('h6260,k);bus.read32('h6264,value);end
                if(value[(k%4)*8+:8]!==line[(count-1-k)*8+:8])$fatal(1,"ASCII reply byte %d",k);
            end
        end
    endtask
    task stage_rtcm;
        input corrupt;
        begin
            bus.write32('h6244,1029);bus.write32('h6248,1);
            for(i=0;i<258;i=i+1)begin
                word_value=0;
                if(i*4<1029)word_value[7:0]=rtcm[i*4];
                if(i*4+1<1029)word_value[15:8]=rtcm[i*4+1];
                if(i*4+2<1029)word_value[23:16]=rtcm[i*4+2];
                if(i*4+3<1029)word_value[31:24]=rtcm[i*4+3];
                if(corrupt && i==257)word_value=word_value^1;
                bus.write32('h6268,word_value);
            end
        end
    endtask
    task version_reply;
        input corrupt;
        integer k;
        begin
            send_byte(8'hfc);send_byte(8'h39);send_byte(40);send_byte(7);send_byte(7);
            send_byte(8'h81);send_byte(corrupt ? 8'hae : 8'haf);
            for(k=0;k<40;k=k+1)send_byte(k);
            send_byte(8'hfd);
        end
    endtask
    defparam dut.command_mailbox.ENTRY_MS=60;
    defparam dut.command_mailbox.PROMPT_MS=70;
    defparam dut.command_mailbox.RECOVERY_MS=20;
    task navigation;
        input corrupt;integer k;
        begin
            send_ascii_reply(56'hfc5066076b0000,7);
            for(k=0;k<102;k=k+1)send_byte(k==0 && corrupt);
            send_byte(8'hfd);
        end
    endtask
    task reboot_prompt;
        reg [159:0] commands;integer k;
        begin
            commands={"#fconfig",16'h0d0a,"#freboot",16'h0d0a};
            stage_ascii({"#freboot",16'h0d0a},10);base=tx_count;bus.write32('h6240,1);
            wait(tx_count==base+10);#20000;send_ascii_reply({"*#OK",16'h0d0a},6);
            wait(tx_count==base+20);#20000;bus.expect_error(1,'h6248,5);
            for(k=0;k<20;k=k+1)if(wire_bytes[base+k]!==commands[(19-k)*8+:8])$fatal(1,"reboot byte %d",k);
        end
    endtask
    reg [95:0] query;
    initial begin
        $readmemh("rtcm_max.hex",rtcm);$readmemh("rtcm_main_expected.hex",main_expected);
        repeat(5)@(negedge clk);rst=1;
        bus.write32('h6210,100000);bus.write32('h6270,100);
        bus.write32('h6244,7);bus.write32('h6268,'h736d6623);bus.write32('h6268,'h000a0d67);
        bus.expect_error(1,'h6240,1); // disabled cannot reserve the UART
        bus.write32('h6204,1);bus.write32('h6240,1);bus.expect_error(1,'h6244,7);
        wait(tx_count==7);#20000;send_byte("#");send_byte("O");send_byte("K");send_byte(13);send_byte(10);
        wait_done;if(value[7:0]!=0)$fatal(1,"EPSILON response result %h",value);
        bus.read32('h625c,value);if(value!=5)$fatal(1,"EPSILON response length");
        bus.read32('h6264,value);if(value!='h0d4b4f23)$fatal(1,"EPSILON raw response");
        if(wire_bytes[0]!="#" || wire_bytes[6]!=10)$fatal(1,"EPSILON ASCII wire command");
        stage_ascii({"#fparam get GPIO_2_FUNCTION",8'd13,8'd10},29);
        base=tx_count;bus.write32('h6240,1);
        // The peer may answer CR while the mailbox is still transmitting LF.
        wait(tx_count==base+28);
        send_ascii_reply({"GPIO_2_FUNCTION=1",8'd13,8'd10},19);
        check_ascii_reply({"GPIO_2_FUNCTION=1",8'd13,8'd10},19);
        stage_ascii({"#fparam get COMM_BAUD1",8'd10},23);
        base=tx_count;bus.write32('h6240,1);wait(tx_count==base+23);#20000;
        send_byte(8'hfc);send_byte("G");send_ascii_reply("COMM_BAUD1=8",12);
        check_ascii_reply("COMM_BAUD1=8",12);
        stage_ascii({"#fconfig",8'd13,8'd10},10);
        base=tx_count;bus.write32('h6240,1);wait(tx_count==base+10);#20000;
        send_byte("C");send_byte("*");send_byte("#");send_byte("O");send_byte("K");
        check_ascii_reply("*#OK",4);
        stage_ascii({"#fparam get GPIO_2_FUNCTION",8'd13,8'd10},29);
        base=tx_count;bus.write32('h6240,1);wait(tx_count==base+29);#20000;
        send_byte("#");send_byte("E");send_byte("R");send_byte("R");
        check_ascii_reply("#ERR",4);
        bus.write32('h6274,1);bus.write32('h6278,100000);observe_secondary=1;
        stage_rtcm(0);base=tx_count;bus.write32('h6240,1);wait_done;
        if(value[7:0]!=0 || tx_count!=base+1029)$fatal(1,"RTCM full frame transmission %h %0d",value,tx_count-base);
        for(i=0;i<1029;i=i+1)if(wire_bytes[base+i]!=rtcm[i])$fatal(1,"RTCM wire byte %0d",i);
        bus.write32('h6274,0);observe_secondary=0;
        stage_rtcm(0);base=tx_count;bus.write32('h6240,1);wait_done;
        if(value[7:0]!=0 || tx_count!=base+1069)$fatal(1,"MAIN FDILink RTCM framing length");
        for(i=0;i<1069;i=i+1)if(wire_bytes[base+i]!=main_expected[i])$fatal(1,"MAIN FDILink header/CRC/payload byte %0d",i);
        bus.read32('h627c,value);if(value!=2058)$fatal(1,"RTCM payload accounting");
        stage_rtcm(1);base=tx_count;bus.write32('h6240,1);wait_done;
        if(value[7:0]!=3 || tx_count!=base)$fatal(1,"RTCM CRC accepted");
        // Five RTCM fragments consumed sequence numbers 0..4.
        bus.write32('h6248,2);bus.write32('h6244,4);bus.write32('h6268,'h39);
        bus.write32('h6274,1);bus.expect_error(1,'h6240,1);bus.write32('h6274,0);
        base=tx_count;bus.write32('h6240,1);wait(tx_count==base+12);#20000;
        query=96'hfca0040591df9e39000000fd;
        for(i=0;i<12;i=i+1)if(wire_bytes[base+i]!==query[(11-i)*8+:8])$fatal(1,"version request byte %d",i);
        send_byte(8'hfc);send_byte(8'h53);send_byte(4);send_byte(7);send_byte(8'h44);
        send_byte(8'h61);send_byte(8'h31);send_byte(0);send_byte(1);send_byte(2);send_byte(3);send_byte(8'hfd);
        version_reply(1);bus.read32('h624c,value);if(!value[16])$fatal(1,"accepted invalid reply");
        version_reply(0);wait_done;if(value!==32'h20000)$fatal(1,"missing version reply");
        bus.read32('h625c,value);if(value!==40)$fatal(1,"version length");
        for(i=0;i<40;i=i+4)begin
            bus.write32('h6260,i);bus.read32('h6264,value);
            if(value!==32'h03020100+i*32'h01010101)$fatal(1,"version word %d",i);
        end
        base=tx_count;bus.write32('h6268,'h38);bus.write32('h6240,1);wait_done;
        if(value[7:0]!=7 || tx_count!=base)$fatal(1,"unexpected version target");
        bus.write32('h6268,'h39);bus.write32('h6240,1);wait_done;
        if(value[7:0]!=1)$fatal(1,"version timeout");
        bus.read32('h625c,value);if(value!==0)$fatal(1,"stale version");
        bus.write32('h6244,1);bus.expect_error(1,'h6240,1); // incomplete staging
        bus.expect_error(1,'h6244,1030);bus.expect_error(1,'h6260,2048);
        bus.write32('h6244,7);bus.write32('h6248,0);bus.write32('h6268,'h736d6623);bus.write32('h6268,'h000a0d67);
        bus.write32('h6240,1);wait_done;if(value[7:0]!=1)$fatal(1,"ASCII response timeout");
        bus.expect_error(1,'h6248,6);
        bus.write32('h6248,4);stage_ascii(32'h00ff7900,4);base=tx_count;
        bus.write32('h6274,1);bus.expect_error(1,'h6240,1);bus.write32('h6274,0);
        bus.write32('h6240,1);wait(tx_count==base+4);#20000;
        if({wire_bytes[base],wire_bytes[base+1],wire_bytes[base+2],wire_bytes[base+3]}!==32'h00ff7900)$fatal(1,"raw TX");
        send_ascii_reply(40'h000dffff00,5);check_ascii_reply(40'h000dffff00,5);
        bus.write32('h6248,5);bus.write32('h6274,1);observe_secondary=1;
        stage_ascii({"y",16'h0d0a},3);base=tx_count;bus.write32('h6240,1);wait_done;
        if(value!==32'h20000 || tx_count!=base+3 || wire_bytes[base]!="y")$fatal(1,"raw secondary TX");
        bus.write32('h6274,0);observe_secondary=0;
        bus.write32('h6248,3);stage_ascii({"#freset",16'h0d0a},9);base=tx_count;bus.write32('h6240,1);wait_done;
        if(value!==32'h20007 || tx_count!=base)$fatal(1,"invalid reboot token");
        reboot_prompt;send_ascii_reply("!(y/n)",6);wait_done;
        if(value!==32'h20006 || tx_count!=base+20)$fatal(1,"unsafe confirmation");
        reboot_prompt;send_ascii_reply("(y/n)",5);bus.write32('h6204,0);wait_done;
        if(value!==32'h20004 || tx_count!=base+20)$fatal(1,"cancelled reboot confirmed");
        bus.write32('h6204,1);reboot_prompt;send_ascii_reply("(y/n)",5);
        wait(tx_count==base+23);wait_done;
        if(value!==32'h20001 || tx_count!=base+23)$fatal(1,"missing navigation or duplicate confirmation");
        reboot_prompt;send_ascii_reply("(y/n)",5);
        #60000000;if(tx_count!=base+20)$fatal(1,"early confirmation");
        wait(tx_count==base+23);#20000;
        if({wire_bytes[base+20],wire_bytes[base+21],wire_bytes[base+22]}!==24'h790d0a)$fatal(1,"confirmation");
        navigation(0);navigation(1);bus.read32('h624c,value);if(!value[16])$fatal(1,"early or bad navigation accepted");
        navigation(0);wait_done;if(value!==32'h20000)$fatal(1,"navigation did not complete reboot");
        stage_rtcm(0);base=tx_count;bus.write32('h6240,1);
        wait(tx_count>base);bus.expect_error(1,'h6204,3);bus.write32('h6204,0);wait_done;
        if(value[7:0]!=4 || tx_count!=base+1069)$fatal(1,"RTCM disable truncated a frame");
        $display("TEST_PASS tb_epsilon_downlink guarded reboot/navigation and binary mailbox, version request/CRC/timeout, MAIN UART ASCII response, full 1029-byte RTCM CRC24Q, MAIN FDILink 0x73 five fragments/CRC8/CRC16, secondary UART, no partial/invalid TX, busy/disabled/size rejection, timeout");$finish;
    end
    initial begin #(64'd2000000000);$fatal(1,"EPSILON downlink timeout");end
endmodule
