module mpu6050_controller #(
    parameter SAMPLE_TIMER_MAX = 500_000
)(
    input wire clk,
    input wire reset_n,
// giao tiếp với mạch I2C Master
    output reg cmd_start,
    output reg cmd_stop,
    output reg cmd_write,
    output reg cmd_read,
    output reg ack_in,
    output reg [7:0] i2c_data_in,

    input wire [7:0] i2c_data_out,
    input wire i2c_done_tick,
    input wire i2c_ack_error,
//tín hiệu trạng thái đưa ra ngoài
    output reg init_done, //đã đánh thức mpu6050 thành công = 1
    output reg error_flag, // báo lỗi giao tiếp (NACK)
//dữ liệu gia tốc 3 trục
    output reg [15:0] accel_x,
    output reg [15:0] accel_y,
    output reg [15:0] accel_z,
    output reg data_valid //bật 1 chu kỳ clk khi có mẫu mới
);
//bảng trạng thái FSM
localparam S_IDLE = 4'd0;
//nhánh khởi tạo
    localparam S_INIT_START      = 4'd1;
    localparam S_INIT_DEV_ADDR   = 4'd2;
    localparam S_INIT_REG_ADDR   = 4'd3;
    localparam S_INIT_REG_DATA   = 4'd4;
    localparam S_INIT_STOP       = 4'd5;
    // Nhánh đọc dữ liệu (Periodic Read)
    localparam S_WAIT_TIMER      = 4'd6;
    localparam S_READ_START1     = 4'd7;
    localparam S_READ_DEV_W      = 4'd8;
    localparam S_READ_REG_PTR    = 4'd9;
    localparam S_READ_START2     = 4'd10; // Repeated START
    localparam S_READ_DEV_R      = 4'd11;
    localparam S_READ_BYTES      = 4'd12;
    localparam S_READ_STOP       = 4'd13;
    localparam S_ERROR           = 4'd14;
reg [3:0] state;
reg cmd_sent;
reg [2:0] byte_cnt;
reg [18:0] timer_cnt;
//reg [7:0] raw_bytes [0:5]; // bộ nhớ tạm chứa 6 byte đọc về
always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        state <= S_IDLE;
        cmd_start <= 1'b0;
        cmd_stop <= 1'b0;
        cmd_write <= 1'b0;
        cmd_read <= 1'b0;
        i2c_data_in <= 8'd0;
        init_done <= 1'b0;
        error_flag <= 1'b0;
        accel_x <= 16'd0;
        accel_y <= 16'd0;
        accel_z <= 16'd0;
        data_valid <= 1'b0;
        cmd_sent <= 1'b0;
        byte_cnt <= 3'd0;
        timer_cnt <= 19'd0;
        ack_in <= 1'b0;
    end else begin
        cmd_start <= 1'b0;
        cmd_write <= 1'b0;
        cmd_read <= 1'b0;
        cmd_stop <= 1'b0;
        data_valid <= 1'b0;
        case (state)
        S_IDLE: begin
            cmd_sent <= 1'b0;
            init_done <= 1'b0;
            state <= S_INIT_START;
        end
        S_INIT_START: begin
            if (!cmd_sent) begin
                cmd_start <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= S_INIT_DEV_ADDR;
            end
        end
        S_INIT_DEV_ADDR: begin
            if (!cmd_sent) begin
                cmd_write <= 1'b1;
                i2c_data_in <= 8'hD0; //địa chỉ mpu6050
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= i2c_ack_error ? S_ERROR:S_INIT_REG_ADDR;
            end
        end
        S_INIT_REG_ADDR: begin
            if (!cmd_sent) begin
                i2c_data_in <= 8'h6B;
                cmd_write <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= i2c_ack_error ? S_ERROR:S_INIT_REG_DATA;
            end
        end
        S_INIT_REG_DATA: begin
            if (!cmd_sent) begin
                i2c_data_in <= 8'h00; //đánh thức mpu6050, xóa cờ sleep
                cmd_write <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= i2c_ack_error ? S_ERROR:S_INIT_STOP;
            end
        end
        S_INIT_STOP: begin
            if (!cmd_sent) begin
                cmd_stop <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                init_done <= 1'b1;
                timer_cnt <= 19'd0;
                state <= S_WAIT_TIMER;
            end
        end
            /////// giai đoạn đọc dữ liệu từ mpu6050, định kỳ 100Hz
        S_WAIT_TIMER: begin
            if (timer_cnt == SAMPLE_TIMER_MAX - 1) begin
                timer_cnt <= 19'd0;
                state <= S_READ_START1;
            end else begin
                timer_cnt <= timer_cnt + 1;
            end
        end
        S_READ_START1: begin //bắt đầu đọc
           if (!cmd_sent) begin
               cmd_start <= 1'b1;
               cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
               cmd_sent <= 1'b0;
               state <= S_READ_DEV_W;
            end
        end
        S_READ_DEV_W: begin
            if (!cmd_sent) begin
                i2c_data_in <= 8'hD0;
                cmd_write <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= i2c_ack_error ? S_ERROR:S_READ_REG_PTR;
            end
        end
        S_READ_REG_PTR: begin //gửi 0x3B (trỏ vào accel_xout_high)
            if (!cmd_sent) begin
                i2c_data_in <= 8'h3B;
                cmd_write <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= i2c_ack_error ? S_ERROR:S_READ_START2;
            end
        end
        S_READ_START2: begin //repeated start
            if (!cmd_sent) begin
                cmd_start <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                state <= S_READ_DEV_R;
            end
        end
        S_READ_DEV_R: begin //gửi 0xD1 (đọc)
            if (!cmd_sent) begin
                i2c_data_in <= 8'hD1;
                cmd_write <= 1'b1;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                byte_cnt <= 3'd0;
                state <= i2c_ack_error ? S_ERROR:S_READ_BYTES;
            end
        end
        S_READ_BYTES: begin //vòng lặp nhận 6 byte dữ liệu
            if (!cmd_sent) begin
                cmd_read <= 1'b1;
                ack_in <= (byte_cnt == 3'd5) ? 1'b1:1'b0;
                cmd_sent <= 1'b1;
            end else if (i2c_done_tick) begin
                cmd_sent <= 1'b0;
                case (byte_cnt)
        3'd0: accel_x[15:8] <= i2c_data_out;
        3'd1: accel_x[7:0]  <= i2c_data_out;
        3'd2: accel_y[15:8] <= i2c_data_out;
        3'd3: accel_y[7:0]  <= i2c_data_out;
        3'd4: accel_z[15:8] <= i2c_data_out;
        3'd5: accel_z[7:0]  <= i2c_data_out;
            endcase
                if (byte_cnt == 3'd5) begin
                    state <= S_READ_STOP;
                end else begin
                    byte_cnt <= byte_cnt + 1;
                end
            end
        end
        S_READ_STOP: begin // kết thúc phiên đọc và chốt dữ liệu
    if (!cmd_sent) begin
        cmd_stop <= 1'b1;
        cmd_sent <= 1'b1;
    end else if (i2c_done_tick) begin
        cmd_sent   <= 1'b0;
        data_valid <= 1'b1;
        timer_cnt  <= 19'd0;
        state      <= S_WAIT_TIMER; // quay lại chờ nhịp tiếp theo
    end
end
        S_ERROR: begin
            error_flag <= 1'b1;
        end
        endcase
    end
end
endmodule