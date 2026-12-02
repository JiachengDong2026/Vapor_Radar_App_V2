`timescale 1ns/1ps
module tb_nv_flash_records;
reg clk=0,rst=0,start=0,wr=0,miso=1;always #5 clk=~clk;
reg [1:0] cmd;reg [7:0] index;reg [31:0] din;wire [31:0] dout;wire done,fail,cs,sck,mosi;wire [1:0] src;
nv_flash_records #(.DIV(1),.ID_RETRY_TICKS(16)) dut(clk,rst,start,cmd,index,wr,din,dout,done,fail,src,miso,cs,sck,mosi);
reg [7:0] flash[0:4095],incoming,outgoing,opcode,flags=8'h80;
integer ident_reads=0, floating_reads=2;
reg [31:0] location; integer nbits=0,bytes=0,pages=0,erases=0,j,k,busy_reads=0;reg wel=0;    always @(negedge cs) begin bytes=0; nbits=0; incoming=0; location=0; opcode=0; end
    always @(posedge sck) if(!cs) begin
        incoming={incoming[6:0],mosi}; nbits=nbits+1;
        if (nbits==8) begin
            if (bytes==0) opcode=incoming;
            else if ((opcode==8'h13 || opcode==8'h12 || opcode==8'hdc) && bytes<=4)
                location={location[23:0],incoming};
            else if (opcode==8'h12) begin
                if (!wel || bytes>260 || location[31:18]!=14'h7f) $fatal(1,"page address or WEL");
                flash[{location[17:16],location[9:0]}+bytes-5]=flash[{location[17:16],location[9:0]}+bytes-5]&incoming;
            end
            bytes=bytes+1; nbits=0;
        end
    end
    always @(negedge sck) if(!cs) begin
        case(opcode)
            8'h9f: if(ident_reads<floating_reads)outgoing=8'hff;else case(bytes) 1:outgoing=8'h20;2:outgoing=8'hbb;default:outgoing=8'h19;endcase
            8'h05: outgoing={6'b0,wel,(busy_reads!=0)};
            8'h70: outgoing=flags;
            8'h13: outgoing=flash[{location[17:16],location[9:0]}+bytes-5];
            default: outgoing=8'hff;
        endcase
        miso=outgoing[7-nbits];
    end
    always @(posedge cs) begin
        case(opcode)
            8'h9f: ident_reads=ident_reads+1;
            8'h06: wel=1;
            8'h05: if(busy_reads>0) busy_reads=busy_reads-1;
            8'hdc: begin
                if (!wel || bytes!=5 || location[31:18]!=14'h7f || location[15:0]!=0) $fatal(1,"erase range");
                for(j=0;j<1024;j=j+1) flash[{location[17:16],10'b0}+j]=255;
                wel=0; busy_reads=1; erases=erases+1;
            end
            8'h12: begin
                if(rst && (bytes!=261 || location[31:18]!=14'h7f || location[7:0]!=0)) $fatal(1,"page sequence bytes=%d address=%h",bytes,location);
                pages=pages+1; wel=0; busy_reads=1;
            end
        endcase
    end
    task run;input [1:0] c;begin @(negedge clk);cmd=c;start=1;@(negedge clk);start=0;wait(done);if(fail)$fatal(1,"failed cmd %d",c);@(negedge clk);end endtask
    task power;begin @(negedge clk);rst=0;repeat(4)@(negedge clk);rst=1;run(0);end endtask
    task fill;input integer n;begin for(k=0;k<253;k=k+1)begin @(negedge clk);wr=1;index=k;din=n+k;end @(negedge clk);wr=0;index=0;end endtask
    initial begin
        for(k=0;k<4096;k=k+1)flash[k]=255;
        power;if(src!=0 || ident_reads!=3 || erases!=0 || pages!=0)$fatal;
        fill(5);run(2);fill(6);run(1);fill(0);power;if(src!=1 || dout!==6)$fatal;
        fill(7);@(negedge clk);cmd=1;start=1;@(negedge clk);start=0;wait(opcode==8'h12 && bytes==80);@(negedge clk);rst=0;
        power;if(src!=1 || dout!==6)$fatal;
        flash[1024]=flash[1024]^1;power;if(src!=2 || dout!==5)$fatal;
        flash[3072]=flash[3072]^1;power;if(src!=0)$fatal;
        ident_reads=0;floating_reads=100;
        @(negedge clk);cmd=0;start=1;@(negedge clk);start=0;wait(done);
        if(!fail || ident_reads!=8 || wel)$fatal(1,"missing chip retry limit");
        $display("PASS nv_flash_records cold boot, torn write, user default, factory fallback");$finish;
    end
    initial begin #50000000;$fatal(1,"watchdog");end
endmodule
