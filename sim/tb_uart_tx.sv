// tb_uart_tx.sv - self-checking testbench for rtl/periph/uart_tx.sv
// A behavioural UART receiver decodes the tx line (centre sampling, checks
// start/stop bits) and compares the received bytes with the sent ones.
`timescale 1ns / 1ps

module tb_uart_tx;
    localparam int CLK_HZ = 27_000_000;
    localparam int BAUD   = 115_200;
    localparam int DIV    = (CLK_HZ + BAUD / 2) / BAUD;   // 234 clocks / bit
    localparam real TCLK  = 1.0e9 / CLK_HZ;               // ns
    localparam int  NBYTES = 40;

    logic clk = 0, rst = 1;
    logic [7:0] data = 0;
    logic start = 0;
    logic tx, busy;

    always #(TCLK / 2) clk = ~clk;

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) dut (.*);

    int errors = 0;
    logic [7:0] sent [0:NBYTES-1];
    int n_sent = 0, n_rcvd = 0;

    // ---------------- behavioural receiver ----------------
    initial begin : rx
        logic [7:0] b;
        forever begin
            @(negedge tx);
            repeat (DIV / 2) @(posedge clk);          // middle of start bit
            if (tx !== 1'b0) begin
                $display("ERROR: false start bit at %0t", $time); errors++;
            end
            for (int i = 0; i < 8; i++) begin
                repeat (DIV) @(posedge clk);
                b[i] = tx;
            end
            repeat (DIV) @(posedge clk);              // middle of stop bit
            if (tx !== 1'b1) begin
                $display("ERROR: bad stop bit at %0t", $time); errors++;
            end
            if (n_rcvd >= n_sent || b !== sent[n_rcvd]) begin
                $display("ERROR: byte %0d received %02h expected %02h",
                         n_rcvd, b, sent[n_rcvd]); errors++;
            end
            n_rcvd++;
        end
    end

    task automatic send(input logic [7:0] v);
        while (busy) @(posedge clk);
        sent[n_sent] = v; n_sent++;
        data  <= v;
        start <= 1'b1;
        @(posedge clk);
        start <= 1'b0;
        data  <= 8'hXX;              // data must only be valid with start
        @(posedge clk);
        if (!busy) begin $display("ERROR: busy not set after start"); errors++; end
    endtask

    // check frame length: busy must last exactly 10 bit times (in clocks)
    int busy_clks = 0, frame_clks = -1;
    always @(posedge clk) begin
        if (busy) busy_clks <= busy_clks + 1;
        else if (busy_clks != 0) begin
            if (frame_clks < 0) frame_clks <= busy_clks;
            if (busy_clks != 10 * DIV) begin
                $display("ERROR: busy lasted %0d clocks, expected %0d", busy_clks, 10 * DIV);
                errors++;
            end
            busy_clks <= 0;
        end
    end

    initial begin
        repeat (5) @(posedge clk);
        rst <= 0;
        repeat (5) @(posedge clk);
        if (tx !== 1'b1 || busy !== 1'b0) begin $display("ERROR: bad idle state"); errors++; end

        send(8'h55); send(8'h00); send(8'hFF); send(8'hA5);
        send("H"); send("i"); send(8'h0D); send(8'h0A);
        // start pulses while busy must be ignored
        start <= 1'b1; data <= 8'h12; @(posedge clk); start <= 1'b0;
        // back-to-back random bytes
        for (int i = n_sent; i < NBYTES; i++) send($urandom);
        while (busy) @(posedge clk);
        repeat (3 * DIV) @(posedge clk);

        if (n_rcvd != NBYTES) begin
            $display("ERROR: received %0d bytes, expected %0d", n_rcvd, NBYTES); errors++;
        end
        $display("uart_tx: %0d bytes sent, %0d received, DIV=%0d (%.0f baud), frame=%0d clocks",
                 n_sent, n_rcvd, DIV, real'(CLK_HZ) / DIV, frame_clks);
        if (errors == 0) $display("ALL TESTS PASSED (tb_uart_tx)");
        else             $display("TEST FAILED (tb_uart_tx): %0d errors", errors);
        $finish;
    end
endmodule
