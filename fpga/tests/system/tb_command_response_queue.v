`timescale 1ns/1ps
module tb_command_response_queue;
    reg clk=0, rst_n=0, s_valid=0, m_ready=0;
    reg [31:0] s_data=0;
    wire admit, pending, s_ready, m_valid;
    wire [31:0] m_data;
    integer sent=0, received=0;
    always #5 clk=~clk;
    command_response_queue #(.WIDTH(32)) dut(.clk(clk), .rst_n(rst_n),
        .admit(admit), .pending(pending), .s_valid(s_valid), .s_ready(s_ready),
        .s_data(s_data), .m_valid(m_valid), .m_ready(m_ready), .m_data(m_data));
    always @(posedge clk) if (rst_n) begin
        if (m_ready && m_valid) begin
            if (m_data !== received[31:0]) $fatal(1,"out of order");
            received=received+1;
        end
        if (s_valid && s_ready) sent=sent+1;
    end
    task push_words;
        input integer count;
        integer i;
        begin
            for (i=0;i<count;i=i+1) begin
                if (!s_ready) $fatal(1,"reserved reply stalled");
                s_valid=1; s_data=sent; @(negedge clk);
            end
            s_valid=0;
        end
    endtask
    initial begin
        repeat(2) @(negedge clk); rst_n=1;
        push_words(1025); // One prefetched word, 1024 words still in BRAM.
        if (!admit || !pending) $fatal(1,"missing last reservation");
        push_words(1024);
        if (admit || s_ready || !m_valid || m_data!==0) $fatal(1,"full boundary");
        repeat(8) @(negedge clk);
        m_ready=1; repeat(1023) @(negedge clk);
        if (admit) $fatal(1,"admitted a command one word too early");
        @(negedge clk);
        if (!admit) $fatal(1,"reservation did not reopen");
        push_words(1024); // simultaneous read/write, including pointer wrap
        wait(received==sent); @(negedge clk);
        if (pending || m_valid) $fatal(1,"not drained");
        m_ready=0; push_words(12); rst_n=0; @(negedge clk);
        if (pending || m_valid || admit) $fatal(1,"stale after reset");
        received=sent; rst_n=1; push_words(1); m_ready=1;
        wait(received==sent); @(negedge clk);
        if (pending) $fatal(1,"post-reset drain");
        $display("COMMAND_RESPONSE_QUEUE_PASS"); $finish;
    end
    initial begin #100000; $fatal(1,"timeout"); end
endmodule
