`timescale 1ns/1ps
module tb_sdfm300_commands;
    reg clk=0;
    always #5 clk=~clk;
    reg rst=0, cv=0, cw=0;
    reg [31:0] ca=0, cd=0;
    reg [3:0] strb=15;
    wire tx, rx, cr, ce;
    wire [31:0] rd;
    wire [3:0] code;
    integer rates[0:6];
    integer ns_bit=2170, observed=0, expected_count=0;
    reg [7:0] expected[0:191];
    reg monitor_active=0;
    sdfm300_model model(.uart_rxd(rx));
    localparam integer BOOT_TICKS=20000;
    sdfm300_uart #(.BOOT_STOP_TICKS(BOOT_TICKS)) dut(
        .sys_clk(clk),.rst_sys_n(rst),.uart_rxd(rx),.uart_txd(tx),
        .timestamp_now(64'd0),.time_sync_valid(1'b0),.time_sync_seq(32'd0),
        .cfg_valid(cv),.cfg_write(cw),.cfg_addr(ca),.cfg_wdata(cd),.cfg_wstrb(strb),
        .cfg_ready(cr),.cfg_error(ce),.cfg_error_code(code),.cfg_rdata(rd),.m_ready(1'b0));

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
    integer j, start, completed=0;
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
        for(j=0;j<7;j=j+1) begin
            wr('h6510,rates[j],15,0);ns_bit=1000000000/rates[j];
            for(start=0;start<2;start=start+1) begin
                queue_command(start!=0);
                wr('h6560,start ? 2 : 0,15,0);
                read_eq('h6564,start ? 5 : 1);
                read_eq('h6568,completed);
                wr('h6560,start ? 0 : 2,15,8);
                wr('h6510,115200,15,8);
                wr('h6504,2,15,8);
                // Disable / FIFO clear cannot truncate an explicit command.
                wr('h6504,1,15,0);wr('h6504,8,15,0);
                wait(observed==expected_count);
                // We sampled the final stop bit at its midpoint: completion is still pending.
                read_eq('h6568,completed);read_eq('h6564,start ? 5 : 1);
                #(ns_bit);repeat(5)@(negedge clk);
                completed=completed+1;
                read_eq('h6568,completed);read_eq('h6564,start ? 6 : 2);
                read_eq('h6504,0);
            end
        end
        // The accepted START above must have cancelled every delayed STOP.
        repeat(BOOT_TICKS*11) @(negedge clk);
        read_eq('h6568,completed);read_eq('h6564,6);
        // STOP transmission and physical distance reception proceed concurrently.
        wr('h6504,1,15,0);
        queue_command(0);
        fork
            wr('h6560,0,15,0);
            model.distance_frame(4354,0);
        join
        wait(observed==expected_count);#(ns_bit);repeat(5)@(negedge clk);
        completed=completed+1;read_eq('h6568,completed);
        read_eq('h6528,1);read_eq('h651c,43540);read_eq('h6520,1);
        read_eq('h6534,3);read_eq('h652c,0);read_eq('h655c,0);
        wr('h6504,2,15,0);repeat(5)@(negedge clk);
        read_eq('h6568,0);read_eq('h6564,0);read_eq('h6510,460800);
        // Abort in the middle of a byte using the actual system reset.
        queue_command(1);wr('h6560,2,15,0);
        #(ns_bit*2);rst=0;
        #(ns_bit*12);
        if(tx!==1)$fatal(1,"reset did not release TX");
        monitor_active=0;expected_count=observed;
        @(negedge clk);rst=1;monitor_active=1;
        read_eq('h6568,0);read_eq('h6564,0);
        queue_command(0);wr('h6560,0,15,0);
        wait(observed==expected_count);#(ns_bit);repeat(5)@(negedge clk);
        read_eq('h6568,1);read_eq('h6564,2);
        #(ns_bit*12);
        // No host, no RX: every frame must be a full vendor STOP. A late
        // module ignoring the first nine still gets the tenth command.
        @(negedge clk);rst=0;repeat(5)@(negedge clk);
        for(j=0;j<10;j=j+1)queue_command(0);
        rst=1;
        repeat(BOOT_TICKS-1)@(negedge clk);
        if(tx!==1 || dut.command_busy || observed!=expected_count-60)$fatal(1,"early boot command");
        repeat(BOOT_TICKS*18)@(negedge clk);
        if(observed!=expected_count)$fatal(1,"missing boot STOP");
        read_eq('h6568,10);read_eq('h6564,2);read_eq('h6504,0);read_eq('h65fc,'h53444601);
        // Local reset re-arms the sequence. Bad writes do not disarm it.
        wr('h6504,2,15,0);repeat(4)@(negedge clk);read_eq('h6568,0);
        queue_command(0);wr('h6560,0,15,0);
        wait(observed==expected_count);#(ns_bit);read_eq('h6568,1);
        wr('h6560,2,1,7);wr('h6504,8,15,0);queue_command(0);
        @(negedge tx);read_eq('h6564,1);read_eq('h6568,1);
        wr('h6560,2,15,8);wr('h6504,2,15,8);wr('h6510,9600,15,8);
        wait(observed==expected_count);read_eq('h6568,1);#(ns_bit);
        read_eq('h6568,2);read_eq('h6564,2);
        // Reset in flight aborts the frame and restarts the delay. An
        // accepted START on the exact due edge wins over automatic STOP.
        @(negedge tx);#(ns_bit*2);rst=0;#(ns_bit*12);
        @(negedge clk);rst=1;queue_command(1);
        repeat(BOOT_TICKS-2)@(negedge clk);wr('h6560,2,15,0);
        read_eq('h6564,5);read_eq('h6568,0);
        repeat(BOOT_TICKS*18)@(negedge clk);
        if(observed!=expected_count)$fatal(1,"missing manual START");
        read_eq('h6568,1);read_eq('h6564,6);
        $display("TB_SDFM300_COMMANDS_PASS boot STOP, explicit priority, seven baud rates, final stop, busy, strobes, reset, concurrent RX");
        $finish;
    end
    initial begin #60000000;$fatal(1,"watchdog");end
endmodule
