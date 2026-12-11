// ============================================================================
// uart_tx.sv - UART transmitter, 8 data bits, no parity, 1 stop bit (8N1)
// PG-16 calculator peripheral (SPEC.md §1, §5 UART_TX / UART_STATUS, §9)
// ----------------------------------------------------------------------------
// * LSB first, line idles high, start bit = 0, stop bit = 1.
// * `start` is sampled only when `busy` = 0; the byte on `data` is latched in
//   the same cycle, so `data` does not need to be held afterwards.
// * `busy` rises on the clock edge after `start` and stays high until the end
//   of the stop bit (10 bit times). A new byte may be started in the very
//   first cycle in which busy = 0 again (back-to-back frames, no idle gap).
// * Bit period = round(CLK_HZ / BAUD) clocks. 27 MHz / 115200 -> 234 clocks
//   (115385 baud, +0.16 % error - well inside the +/-2 % UART tolerance).
// ============================================================================
`timescale 1ns / 1ps

module uart_tx #(
    parameter int CLK_HZ = 27_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic       clk,
    input  logic       rst,     // synchronous, active high
    input  logic [7:0] data,
    input  logic       start,
    output logic       tx,
    output logic       busy
);
    // Rounded divisor; at least 1 clock per bit.
    localparam int DIV_RAW = (CLK_HZ + BAUD / 2) / BAUD;
    localparam int DIV     = (DIV_RAW < 1) ? 1 : DIV_RAW;
    localparam int CW      = (DIV > 1) ? $clog2(DIV) : 1;

    logic [CW-1:0] baud_cnt;  // counts clocks within one bit period
    logic [3:0]    bit_idx;   // 0 = start, 1..8 = data, 9 = stop
    logic [8:0]    shreg;     // {stop(1), data[7:0]}; start bit sent first

    always_ff @(posedge clk) begin
        if (rst) begin
            tx       <= 1'b1;
            busy     <= 1'b0;
            baud_cnt <= '0;
            bit_idx  <= '0;
            shreg    <= '1;
        end else if (!busy) begin
            tx <= 1'b1;
            if (start) begin
                busy     <= 1'b1;
                tx       <= 1'b0;            // start bit
                shreg    <= {1'b1, data};    // data LSB first, then stop bit
                baud_cnt <= '0;
                bit_idx  <= '0;
            end
        end else begin
            if (baud_cnt == CW'(DIV - 1)) begin
                baud_cnt <= '0;
                if (bit_idx == 4'd9) begin
                    // stop bit finished -> idle (tx already 1)
                    busy <= 1'b0;
                    tx   <= 1'b1;
                end else begin
                    bit_idx <= bit_idx + 4'd1;
                    tx      <= shreg[0];
                    shreg   <= {1'b1, shreg[8:1]};
                end
            end else begin
                baud_cnt <= baud_cnt + 1'b1;
            end
        end
    end

endmodule
