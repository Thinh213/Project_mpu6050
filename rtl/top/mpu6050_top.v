module mpu6050_top #(
    parameter SAMPLE_TIMER_MAX = 500_000
	 )(
    input wire clk,     //clk của altera max ii
    input wire reset_n,

    // 2 chân vật lý giao tiếp i2c
    output wire scl,
    inout wire sda,
	 output wire uart_tx_pin,
    // tín hiệu đèn led báo trạng thái trên kit
    output wire led_init_done,
    output wire led_error
    // Dữ liệu gia tốc đưa tới các khối xử lý tiếp theo
 );
 // dữ liệu gia tốc từ mpu6050
wire [15:0] accel_x;
wire [15:0] accel_y;
wire [15:0] accel_z;
wire        data_valid;
    // kết nối controller và i2c_master
wire       cmd_start;
wire       cmd_stop;
wire       cmd_write;
wire       cmd_read;
wire       ack_in;
wire [7:0] i2c_data_in;
wire [7:0] i2c_data_out;
wire       i2c_busy;
wire       i2c_done_tick;
wire       i2c_ack_error;

// Tín hiệu điều khiển khối UART TX
    reg        uart_start;
    reg  [7:0] uart_data;
    wire       uart_busy;
    wire       uart_done_tick;

// khối fsm điều khiển cấp cao
mpu6050_controller #(
    .SAMPLE_TIMER_MAX (SAMPLE_TIMER_MAX)
) u_ctrl (

    .clk           (clk),
    .reset_n       (reset_n),
    .cmd_start     (cmd_start),
    .cmd_stop      (cmd_stop),
    .cmd_write     (cmd_write),
    .cmd_read      (cmd_read),
    .ack_in        (ack_in),
    .i2c_data_in   (i2c_data_in),
    .i2c_data_out  (i2c_data_out),
    .i2c_done_tick (i2c_done_tick),
    .i2c_ack_error (i2c_ack_error),
    .init_done     (led_init_done),
    .error_flag    (led_error),
    .accel_x       (accel_x),
    .accel_y       (accel_y),
    .accel_z       (accel_z),
    .data_valid    (data_valid)
    );
mpu6050_rtl_controller u_i2c (
    .clk       (clk),
    .reset_n   (reset_n),
    .cmd_start (cmd_start),
    .cmd_stop  (cmd_stop),
    .cmd_write (cmd_write),
    .cmd_read  (cmd_read),
    .ack_in    (ack_in),
    .data_in   (i2c_data_in),
    .data_out  (i2c_data_out),
    .busy      (i2c_busy),
    .ack_error (i2c_ack_error),
    .done_tick (i2c_done_tick),
    .scl       (scl),
    .sda       (sda)
);
uart_tx #(
        .CLK_FREQ  (50_000_000),
        .BAUD_RATE (115_200)
    ) u_uart (
        .clk      (clk),
        .reset_n  (reset_n),
        .tx_data  (uart_data),
        .tx_start (uart_start),
        .tx_out   (uart_tx_pin),     // Đổi từ .tx_pin thành .tx_out
        .tx_busy  (uart_busy),
        .tx_done  (uart_done_tick)   // Đổi từ .tx_done_tick thành .tx_done
    );

// ========================================================
    // FSM ĐÓNG GÓI UART TỐI ƯU (KHÔNG DÙNG THANH GHI ĐỆM TRÙNG LẶP)
    // ========================================================
    localparam PKT_IDLE      = 2'd0;
    localparam PKT_SEND_BYTE = 2'd1;
    localparam PKT_WAIT_DONE = 2'd2;

    reg [1:0] pkt_state;
    reg [2:0] pkt_idx;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            pkt_state  <= PKT_IDLE;
            pkt_idx    <= 3'd0;
            uart_start <= 1'b0;
            uart_data  <= 8'h00;
        end else begin
            uart_start <= 1'b0;

            case (pkt_state)
                PKT_IDLE: begin
                    if (data_valid) begin
                        pkt_idx   <= 3'd0;
                        pkt_state <= PKT_SEND_BYTE;
                    end
                end

                PKT_SEND_BYTE: begin
                    // Đọc trực tiếp từ bus accel mà không cần reg trung gian
                    case (pkt_idx)
                        3'd0: uart_data <= 8'hAA;
                        3'd1: uart_data <= accel_x[15:8];
                        3'd2: uart_data <= accel_x[7:0];
                        3'd3: uart_data <= accel_y[15:8];
                        3'd4: uart_data <= accel_y[7:0];
                        3'd5: uart_data <= accel_z[15:8];
                        3'd6: uart_data <= accel_z[7:0];
                        3'd7: uart_data <= 8'h55;
                    endcase
                    uart_start <= 1'b1;
                    pkt_state  <= PKT_WAIT_DONE;
                end

                PKT_WAIT_DONE: begin
                    if (uart_done_tick) begin
                        if (pkt_idx == 3'd7) begin
                            pkt_state <= PKT_IDLE;
                        end else begin
                            pkt_idx   <= pkt_idx + 1'b1;
                            pkt_state <= PKT_SEND_BYTE;
                        end
                    end
                end

                default: pkt_state <= PKT_IDLE;
            endcase
        end
    end


endmodule