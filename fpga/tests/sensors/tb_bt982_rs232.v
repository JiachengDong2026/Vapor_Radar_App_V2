`timescale 1ns/1ps
module tb_bt982_rs232;
    reg clk=0,rst=0,rx=1,v=0,w=0,ready=0;
    reg [31:0] a=0,d=0;
    reg [63:0] ticks=0;
    wire ack,err,tx,correction,mv,sof,last,online,nav,utc;
    wire [3:0] keep,code;
    wire [31:0] rd,data,flags;
    wire [15:0] src,msg;
    wire [63:0] ts;
    always #20 clk=~clk;
    always @(posedge clk)ticks<=ticks+1;
    epsilon_rs232 #(.SYS_CLK_HZ(25000000),.PASSIVE_MS(1)) dut(
        .sys_clk(clk),.rst_sys_n(rst),.uart_rxd(rx),.uart_txd(tx),.correction_txd(correction),
        .cfg_valid(v),.cfg_write(w),.cfg_addr(a),.cfg_wdata(d),.cfg_wstrb(4'hf),
        .cfg_ready(ack),.cfg_error(err),.cfg_error_code(code),.cfg_rdata(rd),
        .timestamp_now(ticks),.time_sync_valid(1'b1),.time_sync_seq(32'd0),.sync_event_pulse(1'b0),
        .m_valid(mv),.m_ready(ready),.m_data(data),.m_keep(keep),.m_sof(sof),.m_last(last),
        .m_timestamp(ts),.m_flags(flags),.m_source_id(src),.m_msg_id(msg),.online(online),
        .nav_valid(nav),.gnss_time_tag_valid(utc));
    task cfg;input wr;input [31:0] addr,val;input [3:0] expected;begin
        @(negedge clk);v=1;w=wr;a=addr;d=val;#1;
        if(!ack || code!==expected || err!==(expected!=0) || (!wr && !err && rd!==val))
            $fatal(1,"cfg %h read %h status %d",addr,rd,code);
        @(negedge clk);v=0;w=0;
    end endtask
    task serial;input [7:0] b;integer j;begin
        rx=0;#8680;for(j=0;j<8;j=j+1)begin rx=b[j];#8680;end rx=1;#8680;
    end endtask
    reg [2175:0] expected;
    integer count=0,bytes=0,n,j;
    reg guard=0;
    always @(posedge clk)begin
        if(guard && (tx!==1 || correction!==1 || nav || utc))$fatal(1,"BT isolation");
        if(mv && ready)begin
            if(msg!==16'h1202 || src!==16'h42 || flags!==5 || !ts || sof!==(bytes==0))$fatal(1,"raw metadata");
            for(j=0;j<4;j=j+1)if(keep[j])begin
                if(data[j*8+:8]!==expected[(n-1-bytes)*8+:8])$fatal(1,"raw byte %0d",bytes);
                bytes=bytes+1;
            end
            if(last)begin if(bytes!=n)$fatal(1,"raw size");bytes=0;count=count+1;end
        end
    end
    task line;input [2175:0] text;input good;integer i,old;begin
        ready=0;old=count;expected=text;n=272;
        while(n>0 && expected[(n-1)*8+:8]==0)n=n-1;
        for(i=n-1;i>=0;i=i-1)serial(expected[i*8+:8]);
        repeat(80)@(negedge clk);ready=1;repeat(100)@(negedge clk);
        if(count!=old+good)$fatal(1,"line expected %0d received %0d",good,count-old);
    end endtask
    initial begin
        repeat(5)@(negedge clk);rst=1;
        cfg(0,'h6200,'h00420102,0);cfg(0,'h6280,0,0);cfg(0,'h6210,921600,0);
        cfg(1,'h6280,2,7);cfg(1,'h6204,1,0);cfg(1,'h6280,1,8);cfg(1,'h6204,0,0);
        cfg(1,'h6280,1,0);cfg(0,'h6280,1,0);cfg(0,'h6210,115200,0);
        cfg(1,'h6204,1,0);guard=1;cfg(1,'h6280,0,8);cfg(1,'h6240,1,5);cfg(1,'h6274,1,5);
        line({"$GNRMC,073355.00,V,,,,,,,190324,0.0,E,N,V*78",16'h0d0a},1);
        if(!online)$fatal(1,"qualified communication");
        line({"$GNRMC,073355.00,V,,,,,,,190324,0.0,E,N,V*79",16'h0d0a},0);
        line({"#HEADINGA,COM1,9669,98.0,FINE,2306,200053.000,250290,3,18;INSUFFICIENT_OBS,NONE,0.0000,0.0000,0.0000,0.0000,0.0000,0.0000,\"\",0,0,0,0,0,00,0,0*bab92c3d",16'h0d0a},1);
        line({"$GNGGA,073355.00,,,,,0,00,9999.0,,,,,,*4F",16'h0d0a},1);
        cfg(0,'h6220,3,0);cfg(0,'h6224,1,0);
        cfg(1,'h6204,0,0);guard=0;cfg(1,'h6280,0,0);cfg(0,'h6280,0,0);cfg(0,'h6210,921600,0);
        cfg(0,'h6220,0,0);cfg(0,'h6230,0,0);cfg(0,'h6244,0,0);
        $display("BT982_RAW_MODE_PASS");$finish;
    end
    initial begin #100000000;$fatal(1,"timeout");end
endmodule
