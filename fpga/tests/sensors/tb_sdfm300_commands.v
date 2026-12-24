`timescale 1ns/1ps
module tb_sdfm300_commands;
    reg clk=0;
    always #5 clk=~clk;
    reg kick=0,disconnect=0;
    reg rst=0, cv=0, cw=0;
    reg [31:0] ca=0, cd=0;
    reg [3:0] strb=15;
    wire tx, rx, cr, ce;
    wire [31:0] rd;
    wire [3:0] code;
    integer rates[0:6];
    integer ns_bit=2170, observed=0, expected_count=0;
    reg [7:0] expected[0:511];
    reg monitor_active=0;
    sdfm300_model model(.uart_rxd(rx));
    localparam integer BOOT_TICKS=20000;
    sdfm300_uart #(.BOOT_STOP_TICKS(BOOT_TICKS),.QUIET_TICKS(10000),.HOST_TICKS(100000)) dut(
        .host_kick(kick),.host_stop(disconnect),
        .sys_clk(clk),.rst_sys_n(rst),.uart_rxd(rx),.uart_txd(tx),
        .timestamp_now(64'd0),.time_sync_valid(1'b0),.time_sync_seq(32'd0),
        .cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(strb),
        .cfg_ready(cr),.cfg_error(ce),.cfg_error_code(code),.cfg_rdata(rd),.m_ready(1'b1));

    task wr;
        input [31:0] a,d;
        input [3:0] strobes, status;
        begin
            @(negedge clk);cv=1;cw=1;ca=a;cd=d;strb=strobes;
            #1;
            if(!cr || code!==status || ce!==(status!=0))
                $fatal(1,"command write %h data=%h code=%d expected=%d",a,d,code,status);
            @(negedge clk);cv=0;cw=0;
        end
    endtask
    task read_eq;
        input [31:0] a,d;
        begin
            @(negedge clk);cv=1;cw=0;ca=a;
            #1;if(!cr || ce || rd!==d)$fatal(1,"command read %h got=%h expected=%h",a,rd,d);
            @(negedge clk);cv=0;
        end
    endtask
    task queue_command;
        input start;
        begin
            expected[expected_count]=8'h5a;expected[expected_count+1]=8'h0a;
            expected[expected_count+2]=8'h02;expected[expected_count+3]=start ? 8'h02 : 0;
            expected[expected_count+4]=0;expected[expected_count+5]=start ? 8'hf1 : 8'hf3;
            expected_count=expected_count+6;
        end
    endtask

    // Independent pin sampler: validates start, eight data bits and stop at each baud.
    // Global reset may abort a partial byte; it must never count as a sent command.
    reg [7:0] received;
    integer bit_index;
    initial forever begin : receive_byte
        @(negedge tx);
        if(!rst || !monitor_active) disable receive_byte;
        #(ns_bit/2);
        if(!rst || !monitor_active) disable receive_byte;
        if(tx!==0)$fatal(1,"start bit");
        for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
            #(ns_bit);
            if(!rst || !monitor_active) disable receive_byte;
            received[bit_index]=tx;
        end
        #(ns_bit);
        if(!rst || !monitor_active) disable receive_byte;
        if(tx!==1)$fatal(1,"stop bit");
        if(observed>=expected_count || received!==expected[observed])
            $fatal(1,"TX byte %d got=%h expected=%h",observed,received,expected[observed]);
        observed=observed+1;
    end
    integer j;
    initial begin
        rates[0]=9600;rates[1]=19200;rates[2]=38400;rates[3]=115200;
        rates[4]=230400;rates[5]=256000;rates[6]=460800;
        repeat(8)@(negedge clk);rst=1;monitor_active=1;
        read_eq('h65fc,'h53444601);read_eq('h6564,0);read_eq('h6568,0);
        wr('h6560,1,15,7);wr('h6560,3,15,7);wr('h6560,'h100,15,7);
        wr('h6560,0,0,7);wr('h6560,2,1,7);wr('h6560,2,14,7);
        wr('h6561,2,15,5);wr('h6564,0,15,6);wr('h6568,0,15,6);wr('h65fc,0,15,6);
        // Local receive control must never implicitly start the instrument.
        wr('h6504,1,15,0);wr('h6504,0,15,0);wr('h6504,2,15,0);
        repeat(10)@(negedge clk);
        if(tx!==1 || observed!=0)$fatal(1,"unsolicited TX");
        // Each baud: observe STOP before START and completion only at the final stop bit.
        kick=1;
        for(j=0;j<7;j=j+1) begin
            ns_bit=1000000000/rates[j];
            wr('h6510,rates[j],15,0);
            queue_command(0);wait(dut.command_busy);wr('h6560,2,15,8);
            wr('h6510,115200,15,8);wr('h6504,2,15,8);
            wait(observed==expected_count);read_eq('h6568,0);read_eq('h6564,1);
            wait(dut.init_done);read_eq('h6568,1);read_eq('h6564,2);
            wr('h6560,2,15,8);wr('h6504,1,15,0);
            queue_command(1);wr('h6560,2,15,0);read_eq('h6564,5);
            wait(observed==expected_count);read_eq('h6568,1);read_eq('h6564,5);
            wait(!dut.command_busy);read_eq('h6568,2);read_eq('h6564,6);
            queue_command(0);wr('h6560,0,15,0);read_eq('h6520,0);
            wait(dut.init_done);read_eq('h6568,3);read_eq('h6578,1);read_eq('h657c,2);
            wr('h6504,2,15,0);repeat(4)@(negedge clk);
        end
        kick=0;ns_bit=2170;
        // No USB or RX enable. A late module still gets the tenth STOP.
        @(negedge clk);rst=0;repeat(5)@(negedge clk);
        for(j=0;j<10;j=j+1)queue_command(0);
        rst=1;repeat(BOOT_TICKS-1)@(negedge clk);
        if(tx!==1 || dut.command_busy || observed!=expected_count-60)$fatal(1,"early boot command");
        repeat(BOOT_TICKS*18)@(negedge clk);
        if(observed!=expected_count)$fatal(1,"missing boot STOP");
        read_eq('h6568,10);read_eq('h6564,2);read_eq('h6504,0);read_eq('h65fc,'h53444601);
        read_eq('h656c,'h348);read_eq('h6574,9);read_eq('h657c,10);read_eq('h650c,0);
        $display("SDFM_BOOT_PASS no host, ten complete STOP frames, silent, ACK=0");
        // A module booting later must not leak data, even with local RX armed.
        wr('h6504,1,15,0);queue_command(0);model.distance_frame(209,0);
        wait(dut.stop_count==11);wait(dut.init_done);read_eq('h6534,0);read_eq('h6528,0);
        queue_command(1);wr('h6560,2,15,0);wait(!dut.command_busy);
        model.distance_frame(209,1);read_eq('h6570,6);read_eq('h6520,0);
        model.distance_frame(210,0);read_eq('h6520,0);read_eq('h6534,0);
        model.distance_frame(211,0);read_eq('h6520,1);read_eq('h651c,2110);
        if(!dut.running)$fatal(1,"not running");
        // Reset during ranging clears validity, then STOP is autonomous again.
        queue_command(0);rst=0;repeat(5)@(negedge clk);rst=1;
        read_eq('h6520,0);read_eq('h6504,0);wait(dut.init_done);read_eq('h657c,1);
        $display("SDFM_RESET_PASS");
        // Link timeout, replug and late frames cannot restart ranging.
        wr('h6504,1,15,0);wr('h653c,30000,15,0);
        queue_command(1);wr('h6560,2,15,0);wait(!dut.command_busy);
        model.distance_frame(209,0);model.distance_frame(209,0);
        queue_command(0);wait(dut.stop_count==2);read_eq('h6570,7);read_eq('h6520,0);read_eq('h6504,0);
        wait(dut.init_done);queue_command(0);model.distance_frame(211,0);wait(dut.stop_count==3);
        wait(dut.init_done);read_eq('h6520,0);read_eq('h6578,1);
        $display("SDFM_LINK_LOSS_PASS");
        wr('h6504,2,15,0);repeat(4)@(negedge clk);queue_command(0);wait(dut.init_done);
        wr('h6504,1,15,0);wr('h653c,30000,15,0);queue_command(1);wr('h6560,2,15,0);
        queue_command(0);wait(dut.stop_count==2);wait(dut.init_done);read_eq('h6570,5);read_eq('h6578,1);
        // Expired host lease, even with valid frames arriving.
        wr('h653c,200000,15,0);wr('h6504,1,15,0);queue_command(1);wr('h6560,2,15,0);
        wait(!dut.command_busy);model.distance_frame(209,0);model.distance_frame(210,0);
        repeat(4)begin repeat(30000)@(negedge clk);kick=1;@(negedge clk);kick=0;end
        if(!dut.running)$fatal(1,"host lease not renewed");
        queue_command(0);repeat(12)model.distance_frame(210,0);
        wait(dut.stop_count==3);read_eq('h6570,8);read_eq('h6504,0);read_eq('h6520,0);
        $display("SDFM_HOST_LOSS_PASS");
        // A disconnect during START must finish the byte stream and immediately STOP.
        wait(dut.init_done);wr('h6504,1,15,0);queue_command(1);queue_command(0);
        wr('h6560,2,15,0);#20000;disconnect=1;@(negedge clk);disconnect=0;
        wait(dut.stop_count==4);read_eq('h6504,0);read_eq('h6520,0);
        // Hard reset mid-command: no partial frame counted.
        wait(dut.init_done);wr('h6504,1,15,0);queue_command(1);wr('h6560,2,15,0);
        #(ns_bit*2);rst=0;#(ns_bit*12);if(tx!==1)$fatal(1,"reset did not release TX");
        expected_count=observed;queue_command(0);rst=1;wait(dut.init_done);read_eq('h6568,1);
        if(observed!=expected_count)$fatal(1,"missing STOP");
        // Persistent responses are not a successful STOP. Only a new burst
        // after an idle gap can restart the bounded recovery sequence.
        monitor_active=0;rst=0;repeat(4)@(negedge clk);rst=1;
        repeat(50)model.distance_frame(209,0);
        read_eq('h657c,10);read_eq('h6574,9);read_eq('h6570,2);read_eq('h6520,0);
        read_eq('h6534,0);wr('h6504,1,15,0);wr('h6560,2,15,8);
        repeat(15000)@(negedge clk);model.distance_frame(209,0);
        wait(dut.stop_count==11);wait(dut.init_done);read_eq('h6578,0);
        rst=0;repeat(4)@(negedge clk);rst=1;repeat(50)model.distance_frame(209,1);
        read_eq('h657c,10);read_eq('h6570,3);read_eq('h6520,0);
        $display("SDFM_BOUNDED_RETRIES_PASS");
        // A wedged UART never counts as success. START is not retried.
        rst=0;repeat(4)@(negedge clk);rst=1;wait(dut.init_done);
        kick=1;wr('h6504,1,15,0);force dut.tx_ready=0;wr('h6560,2,15,0);
        wait(!dut.command_busy);release dut.tx_ready;read_eq('h6570,4);read_eq('h6578,0);
        wait(dut.stop_count==2);wait(dut.init_done);read_eq('h6520,0);
        force dut.tx_ready=0;wr('h6560,0,15,0);wait(!dut.command_busy);release dut.tx_ready;
        read_eq('h6570,1);wait(dut.stop_count==3);read_eq('h6574,1);
        $display("SDFM_TX_FAILURE_PASS");
        $display("TB_SDFM300_COMMANDS_PASS seven baud rates, final stop bit, busy, strobes, reset and host lease");
        $finish;
    end
    initial begin #130000000;$fatal(1,"watchdog state=%d n=%d/%d",dut.state,observed,expected_count);end
endmodule
