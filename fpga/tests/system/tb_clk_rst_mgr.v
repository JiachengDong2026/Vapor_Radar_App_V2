`timescale 1ns/1ps
module tb_clk_rst_mgr;
    reg refclk=0;always #5 refclk=~refclk;
    reg reset=0,sw=0;wire sys,gpif,rs,rg,locked,persistent;integer n;
    wire fast;
    clk_rst_mgr #(.SIMULATION(1))dut(.ref_clk(refclk),.ext_reset_n(reset),.sw_global_reset(sw),
        .sys_clk(sys),.gpif_clk(gpif),.rst_sys_n(rs),.rst_gpif_n(rg),.clocks_locked(locked),
        .rst_persistent_n(persistent),.adc_fast_clk(fast));
    realtime first_edge;
    initial begin
        #17;reset=1;
        wait(locked);#1;if(rs||rg)$fatal(1,"reset released at lock");
        for(n=0;n<15;n=n+1)begin @(posedge refclk);#1;if(rs||rg)$fatal(1,"release too early");end
        @(posedge refclk);#1;if(!rs||!rg||persistent)$fatal(1,"release missing or persistent early");
        @(posedge refclk);#1;if(!persistent)$fatal(1,"persistent release missing");
        #2;sw=1;#1;if(rs||rg||!persistent)$fatal(1,"not async asserted or persistent lost");
        @(negedge refclk);sw=0;repeat(15)begin @(posedge refclk);#1;if(rs)$fatal(1,"software early release");end
        @(posedge refclk);#1;if(!rs)$fatal(1,"software reset stuck");
        reset=0;#1;if(rs||rg||locked||persistent)$fatal(1,"external reset");
        @(posedge fast);first_edge=$realtime;
        repeat(767)@(posedge fast);
        if($realtime-first_edge<7679.999 || $realtime-first_edge>7680.001)$fatal(1,"ADC clock ratio");
        $display("tb_clk_rst_mgr_PASS");$finish;
    end
    initial begin #100000;$fatal(1,"timeout");end
endmodule
