`timescale 1ns/1ps
module mpu6050_coords_tb ();
localparam integer X_STEP_LSB = 4096;
localparam integer Y_STEP_LSB = 4096;
localparam integer CENTER_ROW = 4;
localparam integer CENTER_COL = 4;
localparam integer INVERT_X = 0;
localparam integer INVERT_Y = 1;
reg clk = 1'b0;
reg reset_n = 1'b0;
reg data_valid = 1'b0;
reg signed [15:0] accel_x = 16'sd0;
reg signed [15:0] accel_y = 16'sd0;
wire [2:0] led_row;
wire [2:0] led_col;
wire pixel_valid;

string stage = "RESET";
mpu6050_to_led_coords #(
    .X_STEP_LSB(X_STEP_LSB),
    .Y_STEP_LSB(Y_STEP_LSB),
    .CENTER_ROW(CENTER_ROW),
    .CENTER_COL(CENTER_COL),
    .INVERT_X  (INVERT_X),
    .INVERT_Y  (INVERT_Y)
) dut (
    .*
);

always #10 clk = ~clk;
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

initial begin
$timeformat (-9, 0, "ns", 0);
stage = "RESET";
repeat (3) @(negedge clk);
if (led_row !== 3'd4 || led_col !== 3'd4 || pixel_valid !== 1'b0) begin
    $fatal (1, "[FAIL] RESET: got (%0d,%0d) valid = %b",led_row,led_col,pixel_valid);
end else begin
    $display("[PASS] RESET (4,4), pixel_valid = 0");
end

reset_n = 1'b1;
@(negedge clk);

stage = "CENTER";
drive_and_check (16'sd0, 16'sd0, 1'b1, 3'd4, 3'd4, 1'b1);
$display ("[PASS] CENTER -> (4,4)");
stage = "RIGHT";
drive_and_check (16'sd4096, 16'sd0, 1'b1, 3'd4, 3'd5, 1'b1);
$display ("[PASS] Coords (4,5)");
stage = "LEFT";
drive_and_check (-16'sd4096, 16'sd0, 1'b1, 3'd4, 3'd3, 1'b1);
$display ("[PASS] Coords (4,3)");
stage = "UP";
drive_and_check (16'sd0, 16'sd4096, 1'b1, 3'd3, 3'd4, 1'b1);
$display ("[PASS] Coords (3,4)");
stage = "DOWN";
drive_and_check (16'sd0, -16'sd4096, 1'b1, 3'd5, 3'd4, 1'b1);
stage = "EDGE POSITIVE";
drive_and_check (16'sd4095, 16'sd0, 1'b1, 3'd4, 3'd4, 1'b1);
$display ("[PASS] Coords (4,4)");
drive_and_check (16'sd4096, 16'sd0, 1'b1, 3'd4, 3'd5, 1'b1);
$display ("[PASS] Coords (4,5)");
stage = "EDGE NEGATIVE";
drive_and_check (-16'sd4095, 16'sd0, 1'b1, 3'd4, 3'd4, 1'b1);
$display ("[PASS] Coords (4,4)");
drive_and_check (-16'sd4096, 16'sd0, 1'b1, 3'd4, 3'd3, 1'b1);
$display ("[PASS] Coords (4,3)");
stage = "BOUNDED";
drive_and_check (16'sd32767, 16'sd0, 1'b1, 3'd4, 3'd7, 1'b1);
$display ("[PASS] Coords (4,7)");
drive_and_check (-16'sd32768, 16'sd0, 1'b1, 3'd4, 3'd0, 1'b1);
$display ("[PASS] Coords (4,0)");
stage = "UNCHANGED";
drive_and_check (16'sd16348, 16'sd16348, 1'b0, 3'd4, 3'd0, 1'b1);
$display ("[PASS] Coords (4,0)");

stage = "UNEXPECTED_RESET";
drive_and_check (16'sd32767, 16'sd0, 1'b1, 3'd4, 3'd7, 1'b1);
$display ("[PASS] Coords (4,7)");
reset_n = 1'b0;
@(negedge clk);
if (led_row !== 3'd4 || led_col !== 3'd4 || pixel_valid !== 1'b0) begin
    $fatal(1, "[FAIL] t=%0t Incorrect coordinates | Led row = %0d | Led col = %0d | Actual valid = %b",$time,led_row,led_col,pixel_valid);
end else begin
    $display ("[PASS] Correct coordinates");
end

$display("[SUMMARY] PASS all mpu6050_to_led_coords testcases!");
$finish;
end

endmodule




