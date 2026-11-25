module mpu6050_led_display #(
    parameter integer STEP_DIV = 50,

    parameter integer X_STEP_LSB = 4096,
    parameter integer Y_STEP_LSB = 4096,

    parameter integer CENTER_ROW = 4,
    parameter integer CENTER_COL = 4,

    parameter integer INVERT_X = 0,
    parameter integer INVERT_Y = 1
)(
    input  wire        clk,
    input  wire        reset_n,

    input  wire        data_valid,
    input  wire [15:0] accel_x,
    input  wire [15:0] accel_y,

    output wire        led_din,
    output wire        led_cs,
    output wire        led_sclk,

    output wire [2:0]  led_row,
    output wire [2:0]  led_col,
    output wire        pixel_valid
);

  
    mpu6050_to_led_coords #(
        .X_STEP_LSB(X_STEP_LSB),
        .Y_STEP_LSB(Y_STEP_LSB),

        .CENTER_ROW(CENTER_ROW),
        .CENTER_COL(CENTER_COL),

        .INVERT_X(INVERT_X),
        .INVERT_Y(INVERT_Y)
    ) u_coords (
        .clk(clk),
        .reset_n(reset_n),

        .data_valid(data_valid),
        .accel_x(accel_x),
        .accel_y(accel_y),

        .led_row(led_row),
        .led_col(led_col),
        .pixel_valid(pixel_valid)
    );

    // Ghép 3 bit hàng và 3 bit cột thành chỉ số 0..63.
    wire [5:0] pixel_index = {led_row, led_col};

    // Bit 63 ứng với (hàng 0, cột 0).
    // Dịch bit 1 tới vị trí cần bật.
    wire [63:0] bitmap = pixel_valid ? (64'h8000_0000_0000_0000 >> pixel_index):64'd0;

    // Khối gửi bitmap ra MAX7219.
    max7219_matrix #(
        .STEP_DIV(STEP_DIV)
    ) u_matrix (
        .clk(clk),
        .reset_n(reset_n),

        .bitmap(bitmap),

        .din(led_din),
        .cs(led_cs),
        .sclk(led_sclk)
    );

endmodule