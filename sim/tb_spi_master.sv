// tb_spi_master.sv - self-checking testbench for rtl/periph/spi_master.sv
// Checks mode-0 framing (SCK idle low, MSB first, sample on rising edge),
// the DC sideband, back-to-back streaming without SCK gaps, and the SCK
// period for HALF_PERIOD = 1 and 2.
`timescale 1ns / 1ps

module spi_check #(parameter int HP = 2, parameter int N = 64) (
    input logic clk, input logic rst, output int errors, output logic done
);
    logic       in_valid = 0, in_dc = 0;
    logic [7:0] in_data = 0;
    logic       in_ready, sck, mosi, dc, busy;

    spi_master #(.HALF_PERIOD(HP)) dut (.*);

    logic [8:0] exp_q [0:N-1];       // {dc, data}
    int n_tx = 0, n_rx = 0, nbit = 0;
    logic [7:0] sh;
    int first_edge = -1, last_edge = 0, cyc = 0;

    always @(posedge clk) cyc <= cyc + 1;

    // slave model: sample MOSI on rising SCK
    always @(posedge sck) begin
        if (first_edge < 0) first_edge = cyc;
        last_edge = cyc;
        sh = {sh[6:0], mosi};
        nbit++;
        if (nbit == 8) begin
            nbit = 0;
            if ({dc, sh} !== exp_q[n_rx]) begin
                $display("ERROR HP=%0d: byte %0d got dc=%b %02h exp dc=%b %02h",
                         HP, n_rx, dc, sh, exp_q[n_rx][8], exp_q[n_rx][7:0]);
                errors++;
            end
            n_rx++;
        end
    end

    // source: keep in_valid high (streaming), new random byte after each fire
    initial begin
        errors = 0; done = 0;
        @(negedge rst);
        repeat (3) @(posedge clk);
        if (sck !== 1'b0) begin $display("ERROR: SCK not idle low"); errors++; end
        for (int i = 0; i < N; i++) begin
            in_valid <= 1'b1;
            in_data  <= $urandom;
            in_dc    <= $urandom;
            #0;
            @(posedge clk);
            while (!(in_valid && in_ready)) @(posedge clk);
            exp_q[i] = {in_dc, in_data};
            n_tx++;
        end
        in_valid <= 1'b0;
        while (busy) @(posedge clk);
        repeat (4) @(posedge clk);
        if (n_rx != N) begin $display("ERROR HP=%0d: %0d bytes received", HP, n_rx); errors++; end
        // gap-free streaming: N*8 rising edges spaced exactly 2*HP clocks
        if (last_edge - first_edge != (N * 8 - 1) * 2 * HP) begin
            $display("ERROR HP=%0d: stream took %0d clocks between first and last edge, expected %0d",
                     HP, last_edge - first_edge, (N * 8 - 1) * 2 * HP);
            errors++;
        end
        if (sck !== 1'b0) begin $display("ERROR: SCK not idle low after stream"); errors++; end
        $display("spi_master HP=%0d: %0d bytes, SCK = clk/%0d, gap-free", HP, n_rx, 2 * HP);
        done = 1;
    end
endmodule

module tb_spi_master;
    logic clk = 0, rst = 1;
    always #18.5 clk = ~clk;
    int e1, e2;
    logic d1, d2;
    spi_check #(.HP(1)) c1 (.clk(clk), .rst(rst), .errors(e1), .done(d1));
    spi_check #(.HP(2)) c2 (.clk(clk), .rst(rst), .errors(e2), .done(d2));
    initial begin
        repeat (4) @(posedge clk);
        rst <= 0;
        wait (d1 && d2);
        if (e1 + e2 == 0) $display("ALL TESTS PASSED (tb_spi_master)");
        else              $display("TEST FAILED (tb_spi_master): %0d errors", e1 + e2);
        $finish;
    end
endmodule
