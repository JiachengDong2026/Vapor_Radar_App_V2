`timescale 1ns/1ps
module tb_nv_parameters;
    reg clk=0;always #5 clk=~clk;
    wire adc_busy;wire [7:0] adc_sdo;
    wire [12:0] ctl;assign ctl[8:4]=0;
    vapor_lidar_top #(.SIMULATION(1),.RAW0_MAX_SAMPLES(64),.RAW1_MAX_SAMPLES(64)) dut(
        .CLK_FPGA_25MHZ(clk),.FPGA_GPIF_CTL(ctl),.FPGA_GPIF_INTN(1'b1),.SYNC_IN(1'b0),
        .LC_UART_RXD(2'b11),.HC2A_UART_RXD(1'b1),.ADC_AD4630_BUSY(adc_busy),.ADC_AD4630_SDO(adc_sdo));
    ad4630_model adc(.rst_n(dut.ADC_AD4630_RSTN),.cnv(dut.ADC_AD4630_CNV),.cs_n(dut.ADC_AD4630_CSN),
        .sck(dut.ADC_AD4630_SCK),.sdi(dut.ADC_AD4630_SDI),.stall_busy(1'b0),.busy(adc_busy),.sdo(adc_sdo));
    wire cs=dut.u_maintenance.cs_n,sck=dut.u_maintenance.sck,mosi=dut.u_maintenance.mosi,rst=dut.rst_control_n;
    reg miso=1;initial force dut.u_maintenance.di[1]=miso;
reg [7:0] flash[0:4095],incoming,outgoing,opcode,flags=8'h80;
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
            8'h9f: case(bytes) 1:outgoing=8'h20;2:outgoing=8'hbb;default:outgoing=8'h19;endcase
            8'h05: outgoing={6'b0,wel,(busy_reads!=0)};
            8'h70: outgoing=flags;
            8'h13: outgoing=flash[{location[17:16],location[9:0]}+bytes-5];
            default: outgoing=8'hff;
        endcase
        miso=outgoing[7-nbits];
    end
    always @(posedge cs) begin
        case(opcode)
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

    reg [31:0] addr;reg [31:0] data,reply;reg wr=0,en=0;
    initial begin force dut.u_decoder.cfg_valid=en;force dut.u_decoder.cfg_addr=addr;
        force dut.u_decoder.cfg_write=wr;force dut.u_decoder.cfg_wdata=data;force dut.u_decoder.cfg_wstrb=4'hf;end
    task bus;input write;input [15:0] a;input [31:0] val;begin
        @(negedge dut.sys_clk);en=1;wr=write;addr=a;data=val;
        @(posedge dut.sys_clk);while(!dut.u_decoder.cfg_ready)@(posedge dut.sys_clk);
        if(dut.u_decoder.cfg_error)$fatal(1,"bus %h value=%h",a,val);reply=dut.u_decoder.cfg_rdata;
        @(negedge dut.sys_clk);en=0;end endtask
    task idle;begin wait(!dut.u_maintenance.nv_busy);bus(0,16'ha104,0);if(reply[3])$fatal(1,"NV failure %h",reply);end endtask
    task cold;begin @(negedge clk);force dut.power_count=0;repeat(20)@(negedge clk);release dut.power_count;
        wait(rst);wait(dut.nv_booting);idle;end endtask
    reg [959:0] bank;integer i;
    task apply_order;input [31:0] order;begin
        bus(1,16'h5060,order);bus(1,16'h50e0,1000000);bus(1,16'h50e4,1000);
        for(i=0;i<30;i=i+1)bus(1,16'h5068+4*i,bank[i*32 +:32]);bus(1,16'h5004,4);
        repeat(180)@(posedge dut.sys_clk);bus(0,16'h5064,0);if(reply!==order)$fatal(1,"apply");
        bus(1,16'ha108,32'h41);idle;end endtask
    task check_order;input integer n;begin bus(0,16'h5064,0);if(reply!==n)$fatal(1,"wanted %0d got %0d",n,reply);
        bus(0,16'h5004,0);if(reply!==0)$fatal(1,"unexpected enable");end endtask
    initial begin for(k=0;k<4096;k=k+1)flash[k]=255;bank=0;for(i=0;i<4;i=i+1)bank[i*240 +:48]=48'h400000000000;
        wait(rst);idle;check_order(4);
        bus(1,16'h6668,0);bus(1,16'h6018,1500);bus(1,16'ha108,32'hfff1);idle;
        cold;check_order(4);bus(0,16'h6668,0);if(reply!==0)$fatal(1,"AI8 mode");
        bus(0,16'h6018,0);if(reply!==1500)$fatal(1,"PTB polling");
        apply_order(5);bus(1,16'ha108,2);idle;apply_order(6);
        cold;check_order(6);bus(1,16'ha108,3);idle;check_order(5);cold;check_order(5);
        flash[0]=flash[0]^1;flash[1024]=flash[1024]^1;cold;check_order(5);
        flash[3072]=flash[3072]^1;cold;check_order(4);
        $display("PASS nv_parameters: real DLIA 5 default, 6 last, restore, CRC fallback and factory 4");$finish;
    end
    initial begin #60000000;$fatal(1,"watchdog state=%d index=%d",dut.u_maintenance.parameters.state,dut.u_maintenance.parameters.index);end
endmodule
