`timescale 1ns/1ps
`default_nettype none
module tb_u2_update_regs;
    reg clk=0,rst=0,quiet=1,valid=0,wr=0,miso=1;
    reg [15:0] addr; reg [31:0] wdata;
    wire ready,error,sck,cs,mosi; wire [31:0] rdata;
    always #5 clk=~clk;
    u2_update_regs #(.DIV(2),.POLL_LIMIT(4),.KEY_HASH(256'h630dcd2966c4336691125448bbb25b4ff412a49c732db2c8abc1b8581bd710dd)) dut(.clk(clk),.rst_n(rst),.quiet(quiet),.eos(1'b1),
        .valid(valid),.wr(wr),.addr(addr),.wdata(wdata),.ready(ready),.error(error),.rdata(rdata),
        .miso(miso),.sck(sck),.cs_n(cs),.mosi(mosi));
    // Pin-level flash model: independent command decoding, WEL and high address byte.
    reg [7:0] flash[0:2047], incoming, outgoing, opcode, flags=8'h80;
    reg [31:0] location; integer nbits=0, bytes=0, pages=0, erases=0, j, k, busy_reads=0;
    reg wel=0; reg [31:0] value;
    always @(negedge cs) begin bytes=0; nbits=0; incoming=0; location=0; opcode=0; end
    always @(posedge sck) if(!cs) begin
        incoming={incoming[6:0],mosi}; nbits=nbits+1;
        if (nbits==8) begin
            if (bytes==0) opcode=incoming;
            else if ((opcode==8'h13 || opcode==8'h12 || opcode==8'hdc) && bytes<=4)
                location={location[23:0],incoming};
            else if (opcode==8'h12) begin
                if (!wel || bytes>260 || location[31:24]!=1) $fatal(1,"page address or WEL");
                flash[(location+bytes-5)%2048]=flash[(location+bytes-5)%2048]&incoming;
            end
            bytes=bytes+1; nbits=0;
        end
    end
    always @(negedge sck) if(!cs) begin
        case(opcode)
            8'h9f: case(bytes) 1:outgoing=8'h20;2:outgoing=8'hbb;default:outgoing=8'h19;endcase
            8'h05: outgoing={6'b0,wel,(busy_reads!=0)};
            8'h70: outgoing=flags;
            8'h13: outgoing=flash[(location+bytes-5)%2048];
            default: outgoing=8'hff;
        endcase
        miso=outgoing[7-nbits];
    end
    always @(posedge cs) begin
        case(opcode)
            8'h06: wel=1;
            8'h05: if(busy_reads>0) busy_reads=busy_reads-1;
            8'hdc: begin
                if (!wel || bytes!=5 || location!=32'h01000000) $fatal(1,"erase range");
                for(j=0;j<2048;j=j+1) flash[j]=255;
                wel=0; busy_reads=1; erases=erases+1;
            end
            8'h12: begin
                if(bytes!=261 || location!=32'h01000000+pages*256) $fatal(1,"page sequence");
                pages=pages+1; wel=0; busy_reads=1;
            end
        endcase
    end
    task bus;
        input write; input [15:0] a; input [31:0] d; input fail;
        begin
            @(negedge clk); valid=1; wr=write; addr=a; wdata=d;
            @(negedge clk); if(!ready || error!==fail) $fatal(1,"bus %h %b %b",a,error,fail);
            value=rdata; valid=0; @(negedge clk);
        end
    endtask
    task wait_done;
        input [7:0] code;
        begin wait(dut.state==0); bus(0,16'ha008,0,0);
            if (value[23:16]!==code) $fatal(1,"operation result %h",value);
        end
    endtask
    initial begin
        repeat (4) @(negedge clk); rst=1;
        bus(1,16'ha01c,3,1); bus(1,16'ha01c,1,0); wait_done(0);
        bus(0,16'ha00c,0,0); if(value!=24'h20bb19) $fatal(1,"id");
        bus(1,16'ha014,32'h01010000,0); bus(1,16'ha020,32'h55324152,1);
        for(k=0;k<8;k=k+1) bus(1,16'ha060+k*4,32'h00010203+32'h04040404*k,0);
        wait(!dut.checking); bus(1,16'ha020,32'h55324152,0);
        bus(1,16'ha018,32'h01010000,0); bus(1,16'ha01c,3,1);
        bus(1,16'ha018,32'h01000800,0); bus(1,16'ha01c,3,1);
        bus(1,16'ha018,32'h01000000,0); bus(1,16'ha01c,3,0); wait_done(0);
        bus(1,16'ha01c,4,1); bus(1,16'ha804,7,1);
        for(k=0;k<512;k=k+1) bus(1,16'ha800+k*4,k^32'h55aa78ee,0);
        bus(1,16'ha01c,4,0); wait_done(0);
        bus(1,16'ha01c,2,0); wait_done(0);
        for(k=0;k<512;k=k+1) begin bus(0,16'ha800+k*4,0,0);
            if(value!==(k^32'h55aa78ee)) $fatal(1,"readback %d %h",k,value);
        end
        if(pages!=8 || erases!=1) $fatal(1,"counts");
        flags=8'h90; bus(1,16'ha01c,3,0); wait_done(2);
        bus(1,16'ha01c,3,1); quiet=0; bus(1,16'ha014,65536,1);
        $display("PASS u2_update_regs"); $finish;
    end
    initial begin #10000000; $fatal(1,"watchdog"); end
endmodule
`default_nettype wire
