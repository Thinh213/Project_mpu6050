module mpu6050_to_led_coords #(
    parameter integer X_STEP_LSB = 4096,
    parameter integer Y_STEP_LSB = 4096,

    parameter integer CENTER_ROW = 4,
    parameter integer CENTER_COL = 4,

    parameter integer INVERT_X = 0,
    parameter integer INVERT_Y = 1
)(
    input wire clk,
    input wire reset_n,
    input wire data_valid,
    input wire [15:0] accel_x,
    input wire [15:0] accel_y,

    output reg [2:0] led_row,
    output reg [2:0] led_col,
    output reg pixel_valid
);

function [2:0] clip_to_matrix;
 input integer value;
 begin
     if (value < 0) begin
        clip_to_matrix = 3'd0;
     end else if (value > 7) begin
        clip_to_matrix = 3'd7;
     end else begin
        clip_to_matrix = value[2:0];
     end
 end 
endfunction

integer x_delta;
integer y_delta;

always @(*) begin
    x_delta = $signed({{16{accel_x[15]}}, accel_x})/X_STEP_LSB;
    y_delta = $signed({{16{accel_y[15]}}, accel_y})/Y_STEP_LSB;
end

always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        led_row <= clip_to_matrix(CENTER_ROW);
        led_col <= clip_to_matrix(CENTER_COL);
        pixel_valid <= 1'b0;
    end else if (data_valid) begin
        led_col <= clip_to_matrix(CENTER_COL + ((INVERT_X != 0) ? -x_delta:x_delta));
        led_row <= clip_to_matrix(CENTER_ROW + ((INVERT_Y != 0) ? -y_delta:y_delta));
        pixel_valid <= 1'b1;
    end
end
endmodule




