`timescale 1ns/1ps
module tb_max7219_matrix ();
localparam integer STEP_DIV = 2;
localparam integer TIMEOUT_NS = 500_000;

reg clk = 1'b0;
reg reset_n = 1'b0;
reg [63:0] bitmap = 64'h8142_2418_1824_4281; // X symbol

wire din;
wire cs;
wire sclk;

string stage = "RESET_IDLE";
reg [15:0] rx_pkt;
integer i;

localparam [15:0] EXPECTED_INIT [0:13] = '{16'h0C00, 16'h0F00, 16'h0900, 16'h0A03, 16'h0B07,
        16'h0100, 16'h0200, 16'h0300, 16'h0400,
        16'h0500, 16'h0600, 16'h0700, 16'h0800,
        16'h0C01};
max7219_matrix #(
    .STEP_DIV (STEP_DIV)
) dut (
    .*
);

always #10 clk = ~clk;

initial begin
    #TIMEOUT_NS;
    $fatal (1, "[FAIL] t=%0t Timeout at stage: %s", $time, stage);
end

task automatic capture_spi_packet (output [15:0] pkt_out);
integer bit_count;
begin
    pkt_out = 16'h0;
    @(negedge cs);
    for (bit_count = 0; bit_count < 16; bit_count = bit_count + 1) begin
        @(posedge sclk);
        if (cs !== 1'b0) begin
            $fatal(1, "[FAIL] t=%0t [%s] CS went high early at bit %d", $time, stage, bit_count);
        end else begin
            pkt_out = {pkt_out[14:0], din};
        end
    end
    @(posedge cs);
    end
endtask

task automatic check_bitmap_rows (
    input [63:0] exp_bitmap,
    input integer start_row,
    input integer end_row
);
integer r;
reg [15:0] got_pkt;
reg [15:0] exp_pkt;
reg [7:0] row_data;
reg [7:0] row_addr;
begin
    for (r = start_row; r <= end_row; r = r + 1) begin
        capture_spi_packet (got_pkt);
        row_addr = 8'(r+1);
        row_data = exp_bitmap [63 - r*8 -: 8];
        exp_pkt = {row_addr, row_data};
if (got_pkt !== exp_pkt) begin
    $fatal(1, "[FAIL] t=%0t [%s] Row %0d mismatch: expected=0x%04h, got=0x%04h",$time, stage, r + 1, exp_pkt, got_pkt);
        end
    end
end
endtask

initial begin
    $timeformat (-9, 0, "ns", 0);
    repeat (3) @(negedge clk);
    if (cs !== 1'b1 || sclk !== 1'b0 || din !== 1'b0) begin
        $fatal (1, "[FAIL] RESET_IDLE: cs=%b, sclk=%b, din=%b", cs, sclk, din);
    end else begin
        $display ("[PASS] RESET_IDLE");
    end

reset_n = 1'b1;
stage = "INIT_SEQUENCE";
for (i = 0; i < 14; i = i + 1) begin
    capture_spi_packet(rx_pkt);
    if (rx_pkt !== EXPECTED_INIT[i]) begin
        $fatal(1, "[FAIL] INIT[%0d] expected=0x%04h, got=0x%04h",i, EXPECTED_INIT[i], rx_pkt);
    end
end
$display("[PASS] INIT_SEQUENCE (14 config & clear commands verified)");

stage = "FRAME_BITMAP";
check_bitmap_rows(64'h8142_2418_1824_4281, 0, 7);
$display("[PASS] FRAME_BITMAP (All 8 rows matched 0x8142_2418_1824_4281)");

stage = "ANTI_TEARING";
check_bitmap_rows(64'h8142_2418_1824_4281, 0, 0);
bitmap = 64'hFFFF_FFFF_FFFF_FFFF;
check_bitmap_rows(64'h8142_2418_1824_4281, 1, 7);
check_bitmap_rows(64'hFFFF_FFFF_FFFF_FFFF, 0, 7);
$display("[PASS] ANTI_TEARING (Snapshot held old frame, updated cleanly on next frame)");
$display("[SUMMARY] ALL TEST PASSED");
$finish;
end
endmodule






