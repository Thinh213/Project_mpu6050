`timescale 1ns/1ps
module tb_led_display ();

localparam integer STEP_DIV = 2;
localparam integer X_STEP_LSB = 4096;
localparam integer Y_STEP_LSB = 4096;
localparam integer CENTER_ROW = 4;
localparam integer CENTER_COL = 4;
localparam integer INVERT_X = 0;
localparam integer INVERT_Y = 1;
localparam integer TIMEOUT_NS = 500_000;

reg clk = 1'b0;
reg reset_n = 1'b0;
reg data_valid = 1'b0;
reg signed [15:0] accel_x = 16'sd0;
reg signed [15:0] accel_y = 16'sd0;

wire led_din;
wire led_cs;
wire led_sclk;
wire [2:0] led_row;
wire [2:0] led_col;
wire pixel_valid;

string stage = "RESET_IDLE";
reg [15:0] rx_pkt;
integer i;

localparam [15:0] EXPECTED_INIT [0:13] = '{
    16'h0C00, 16'h0F00, 16'h0900, 16'h0A03, 16'h0B07,
    16'h0100, 16'h0200, 16'h0300, 16'h0400,
    16'h0500, 16'h0600, 16'h0700, 16'h0800,
    16'h0C01
};

mpu6050_led_display #(
    .STEP_DIV(STEP_DIV),
    .X_STEP_LSB(X_STEP_LSB),
    .Y_STEP_LSB(Y_STEP_LSB),
    .CENTER_ROW(CENTER_ROW),
    .CENTER_COL(CENTER_COL),
    .INVERT_X(INVERT_X),
    .INVERT_Y(INVERT_Y)
) dut (
    .*
);

always #10 clk = ~clk;

initial begin
    #TIMEOUT_NS;
    $fatal (1, "[FAIL] t=%0t Timeout at stage: %s", $time, stage);
end

task automatic drive_and_check (
    input signed [15:0] x_in,
    input signed [15:0] y_in,
    input valid_in,
    input [2:0] exp_row,
    input [2:0] exp_col,
    input exp_valid
);
begin
    @(negedge clk);
    accel_x = x_in;
    accel_y = y_in;
    data_valid = valid_in;
    @(negedge clk);
    data_valid = 1'b0;
    if (led_row !== exp_row || led_col !== exp_col || pixel_valid !== exp_valid) begin
        $fatal(1, "[FAIL] t=%0t Incorrect coordinates | Expected row = %0d, Led row = %0d | Expected col = %0d, led col = %0d | Expected valid = %b, actual valid = %b",$time,exp_row,led_row,exp_col,led_col,exp_valid, pixel_valid);
    end else begin
        $display ("[PASS] Correct coordinates");
    end
end
endtask

task automatic capture_spi_packet (output [15:0] pkt_out);
integer bit_count;
begin
    pkt_out = 16'h0;
    @(negedge led_cs);
    for (bit_count = 0; bit_count < 16; bit_count = bit_count + 1) begin
        @(posedge led_sclk);
        if (led_cs !== 1'b0) begin
            $fatal(1, "[FAIL] t=%0t [%s] CS went high early at bit %d", $time, stage, bit_count);
        end else begin
            pkt_out = {pkt_out[14:0], led_din};
        end
    end
    @(posedge led_cs);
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
if (led_cs !== 1'b1 || led_sclk !== 1'b0 || led_din !== 1'b0) begin
    $fatal (1, "[FAIL] RESET_IDLE: cs=%b, sclk=%b, din=%b", led_cs, led_sclk, led_din);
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

stage = "BLANK_BEFORE_VALID";
check_bitmap_rows (64'h0000_0000_0000_0000, 0, 7);
$display ("[PASS] BLANK_BEFORE_VALID PASSED");
stage = "CENTER_PIXEL";
drive_and_check (16'sd0, 16'sd0, 1'b1, 3'd4, 3'd4, 1'b1);
check_bitmap_rows (64'h0000_0000_0800_0000, 0, 7);
$display ("[PASS] CENTER_PIXEL PASSED");
stage = "CORNER_TOP_LEFT";
drive_and_check (-16'sd32768, 16'sd32767, 1'b1, 3'd0, 3'd0, 1'b1);
check_bitmap_rows (64'h8000_0000_0000_0000, 0, 7);
$display ("[PASS] CORNER_TOP_LEFT PASSED");
stage = "CORNER_BOTTOM_RIGHT";
drive_and_check (16'sd32767, -16'sd32768, 1'b1, 3'd7, 3'd7, 1'b1);
check_bitmap_rows (64'h0000_0000_0000_0001, 0, 7);
$display ("[PASS] CORNER_BOTTOM_RIGHT PASSED");
stage = "HOLD_WHEN_INVALID";
drive_and_check (16'sd0, 16'sd0, 1'b0, 3'd7, 3'd7, 1'b1);
check_bitmap_rows (64'h0000_0000_0000_0001, 0, 7);
$display ("[PASS] HOLD_WHEN_INVALID PASSED");

$display("[SUMMARY] PASS all mpu6050_led_display testcases!");
$finish;
end
endmodule
