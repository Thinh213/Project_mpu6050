`timescale 1ns/1ps
module tb_mpu6050_top ();
localparam integer CLK_FREQ         = 50_000_000;
localparam integer BAUD_RATE        = 2_500_000;
localparam integer UART_BIT_CLKS    = CLK_FREQ / BAUD_RATE; // 20 chu kỳ clk / bit
localparam integer SAMPLE_TIMER_MAX = 10_000;
localparam integer LED_STEP_DIV     = 2;
localparam integer TIMEOUT_NS       = 30_000_000; 

reg clk = 1'b0;
reg reset_n = 1'b0;

wire scl;
tri1 sda;

wire uart_tx_pin;
wire led_init_done;
wire led_error;
wire led_din;
wire led_cs;
wire led_sclk;
wire pixel_valid;

// Tín hiệu điều khiển nội bộ Testbench
string     stage         = "SYS_RESET_IDLE";
reg        sda_drive_low = 1'b0;
reg        inject_nack   = 1'b0;
reg  [7:0] slave_accel_bytes [0:5];

    // Trạng thái của SPI Monitor chạy nền
reg        spi_init_done       = 1'b0;
reg [63:0] active_led_frame    = 64'd0;
reg [63:0] committed_led_frame = 64'd0;
integer    spi_frame_count     = 0;

localparam [15:0] EXPECTED_LED_INIT [0:13] = '{
    16'h0C00, 16'h0F00, 16'h0900, 16'h0A03, 16'h0B07,
    16'h0100, 16'h0200, 16'h0300, 16'h0400,
    16'h0500, 16'h0600, 16'h0700, 16'h0800,
    16'h0C01
};

assign sda = sda_drive_low ? 1'b0 : 1'bz;

mpu6050_top #(
    .SAMPLE_TIMER_MAX (SAMPLE_TIMER_MAX),
    .BAUD_RATE        (BAUD_RATE),
    .CLK_FREQ         (CLK_FREQ),
    .LED_STEP_DIV     (LED_STEP_DIV),
    .X_STEP_LSB       (4096),
    .Y_STEP_LSB       (4096),
    .CENTER_ROW       (4),
    .CENTER_COL       (4),
    .INVERT_X         (0),
    .INVERT_Y         (1)
) dut (
    .*
);

always #10 clk = ~clk;

initial begin
    #TIMEOUT_NS;
    $fatal(1, "[FAIL] t=%0t Timeout at stage: %s", $time, stage);
end

///khối bfm chạy nền
// =========================================================================
    // BFM 1 (CHẠY NỀN - ĐÃ FIX RACE CẠNH CLOCK + HỖ TRỢ WHO_AM_I + IN LOG)
    // =========================================================================
    initial begin : i2c_slave_bfm
        reg       got_start;
        reg       is_repeated_start;
        reg       is_stop;
        reg [7:0] addr_byte;
        reg [7:0] rx_byte;
        reg [7:0] tx_byte;
        reg [7:0] reg_ptr;
        reg       first_wr_byte;
        reg       master_ack;
        integer   b;
        integer   read_idx;

        sda_drive_low = 1'b0;
        reg_ptr       = 8'h00;
        wait (reset_n === 1'b1);

        forever begin
            // Chờ START (thêm #1 để chắc chắn SCL đã ổn định ở mức 1)
            got_start = 1'b0;
            while (!got_start) begin
                @(negedge sda);
                #1;
                if (scl === 1'b1) got_start = 1'b1;
            end

            is_stop = 1'b0;
            while (!is_stop) begin
                is_repeated_start = 1'b0;
                sda_drive_low     = 1'b0;

                fork
                    // Nhánh A: Nhận địa chỉ + thực hiện Write hoặc Read
                    begin : xfer_thread
                        addr_byte = 8'h00;
                        for (b = 7; b >= 0; b = b - 1) begin
                            @(posedge scl);
                            addr_byte[b] = (sda === 1'b0) ? 1'b0 : 1'b1;
                        end

                        // Pha ACK thứ 9 cho byte địa chỉ
                        @(negedge scl);
                        sda_drive_low = ~inject_nack;
                        @(posedge scl);
                        @(negedge scl);
                        sda_drive_low = 1'b0;

                        $display("[I2C-BFM] t=%0t ADDR=0x%02h (%s) -> %s",
                                 $time, addr_byte,
                                 addr_byte[0] ? "RD" : "WR",
                                 inject_nack ? "NACK" : "ACK");

                        if (!inject_nack) begin
                            if (addr_byte[0] == 1'b0) begin
                                // Master WRITE: byte đầu tiên là địa chỉ thanh ghi
                                first_wr_byte = 1'b1;
                                forever begin
                                    rx_byte = 8'h00;
                                    for (b = 7; b >= 0; b = b - 1) begin
                                        @(posedge scl);
                                        rx_byte[b] = (sda === 1'b0) ? 1'b0 : 1'b1;
                                    end
                                    @(negedge scl);
                                    sda_drive_low = ~inject_nack;
                                    @(posedge scl);
                                    @(negedge scl);
                                    sda_drive_low = 1'b0;

                                    if (first_wr_byte) begin
                                        reg_ptr       = rx_byte;
                                        first_wr_byte = 1'b0;
                                        $display("[I2C-BFM] t=%0t   REG_PTR=0x%02h", $time, reg_ptr);
                                    end else begin
                                        $display("[I2C-BFM] t=%0t   WR_DATA=0x%02h (reg 0x%02h)",
                                                 $time, rx_byte, reg_ptr);
                                        reg_ptr = reg_ptr + 8'h01;
                                    end
                                end
                            end else begin
                                // Master READ: trả 0x68 nếu đọc WHO_AM_I (0x75), ngược lại trả 6 byte accel
                                read_idx = 0;
                                forever begin
                                    if (reg_ptr == 8'h75) begin
                                        tx_byte = 8'h68;
                                    end else begin
                                        tx_byte = (read_idx < 6) ? slave_accel_bytes[read_idx] : 8'h00;
                                    end

                                    for (b = 7; b >= 0; b = b - 1) begin
                                        sda_drive_low = ~tx_byte[b];
                                        @(posedge scl);
                                        @(negedge scl);
                                    end
                                    // Nhả SDA để Master gửi ACK (0) hoặc NACK (1)
                                    sda_drive_low = 1'b0;
                                    @(posedge scl);
                                    master_ack = (sda === 1'b0);
                                    @(negedge scl);

                                    $display("[I2C-BFM] t=%0t   RD_DATA=0x%02h (master %s)",
                                             $time, tx_byte, master_ack ? "ACK" : "NACK");

                                    if (master_ack) begin
                                        read_idx = read_idx + 1;
                                    end else begin
                                        forever @(posedge clk);
                                    end
                                end
                            end
                        end else begin
                            forever @(posedge clk);
                        end
                    end

                    // Nhánh B: Bắt STOP (có #1 lọc nhiễu chuyển cạnh cùng clk)
                    begin : stop_watch
                        forever begin
                            @(posedge sda);
                            #1;
                            if (scl === 1'b1) begin
                                is_stop = 1'b1;
                                $display("[I2C-BFM] t=%0t STOP", $time);
                                break;
                            end
                        end
                    end

                    // Nhánh C: Bắt Repeated START (có #1 lọc nhiễu chuyển cạnh cùng clk)
                    begin : rstart_watch
                        forever begin
                            @(negedge sda);
                            #1;
                            if (scl === 1'b1) begin
                                is_repeated_start = 1'b1;
                                $display("[I2C-BFM] t=%0t REPEATED_START", $time);
                                break;
                            end
                        end
                    end
                join_any
                disable fork;
                sda_drive_low = 1'b0;

                if (!is_repeated_start) is_stop = 1'b1;
            end
        end
    end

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

initial begin: spi_monitor
reg [15:0] pkt;
reg [7:0] addr;
reg [7:0] data;
integer k;
wait (reset_n === 1'b1);
for (k = 0; k < 14; k = k + 1) begin
    capture_spi_packet (pkt);
    if (pkt !== EXPECTED_LED_INIT[k]) begin
                $fatal(1, "[FAIL] t=%0t LED INIT[%0d] expected=0x%04h, got=0x%04h",$time, k, EXPECTED_LED_INIT[k], pkt);
        end
    end
    spi_init_done = 1'b1;
    forever begin
        capture_spi_packet (pkt);
        addr = pkt[15:8];
        data = pkt[7:0];
        if (addr >= 8'h01 && addr <= 8'h08) begin
            active_led_frame[63 - (addr - 1)*8 -: 8] = data;
            if (addr == 8'h08) begin
                committed_led_frame = active_led_frame;
                spi_frame_count = spi_frame_count + 1;
            end
        end
    end
end

task automatic capture_uart_byte (output[7:0] rx_byte);
integer b;
begin
    rx_byte = 8'h00;
    @(negedge uart_tx_pin);
    repeat (UART_BIT_CLKS/2) @(posedge clk);
    if (uart_tx_pin !== 1'b0) begin
        $fatal (1, "[FAIL] t=%0t [%s] UART Start bit error!", $time, stage);
    end
    for (b = 0; b < 8; b = b + 1) begin
        repeat (UART_BIT_CLKS) @(posedge clk);
        rx_byte[b] = uart_tx_pin;
    end
    repeat (UART_BIT_CLKS) @(posedge clk);
    if (uart_tx_pin !== 1'b1) begin
        $fatal (1, "[FAIL] t=%0t [%s] UART Stop bit error!", $time, stage);
    end
end
endtask

task automatic set_slave_accel (
    input signed [15:0] x_val,
    input signed [15:0] y_val,
    input signed [15:0] z_val
);
begin
    slave_accel_bytes[0] = x_val[15:8];
    slave_accel_bytes[1] = x_val[7:0];
    slave_accel_bytes[2] = y_val[15:8];
    slave_accel_bytes[3] = y_val[7:0];
    slave_accel_bytes[4] = z_val[15:8];
    slave_accel_bytes[5] = z_val[7:0];
end
endtask

task automatic check_e2e_sample (
    input signed [15:0] exp_x,
    input signed [15:0] exp_y,
    input signed [15:0] exp_z,
    input [63:0] exp_bitmap
);
reg [7:0] rx_pkt [7:0];
integer m;
integer target_frame;
reg [63:0] got_uart_pkt;
reg [63:0] exp_uart_pkt;
begin
    for (m = 0; m < 8; m = m + 1) begin
        capture_uart_byte(rx_pkt[m]);
    end
got_uart_pkt = {rx_pkt[0], rx_pkt[1], rx_pkt[2], rx_pkt[3], rx_pkt[4], rx_pkt[5], rx_pkt[6], rx_pkt[7]};
exp_uart_pkt = {8'hAA, exp_x, exp_y, exp_z, 8'h55};
if (got_uart_pkt !== exp_uart_pkt) begin
    $fatal(1, "[FAIL] t=%0t [%s] UART mismatch: expected=0x%016h, got=0x%016h",$time, stage, exp_uart_pkt, got_uart_pkt);
end 
if (pixel_valid !== 1'b1) begin
    $fatal(1, "[FAIL] t=%0t [%s] pixel_valid is 0 after receiving sample!",$time, stage);
end

target_frame = spi_frame_count + 2;
wait (spi_frame_count >= target_frame);

if (committed_led_frame !== exp_bitmap) begin
    $fatal (1, "[FAIL] t=%0t [%s] LED bitmap mismatch: expected=0x%016h, got=0x%016h",$time, stage, exp_bitmap, committed_led_frame);
end
end
endtask

initial begin
    $timeformat (-9, 0, "ns", 0);
set_slave_accel(16'sd0, 16'sd0, 16'sh1234);

repeat (5) @(negedge clk);
if (led_init_done !== 1'b0 || led_error !== 1'b0 || uart_tx_pin !== 1'b1 ||
led_cs !== 1'b1 || led_sclk !== 1'b0 || led_din !== 1'b0 || pixel_valid !== 1'b0) begin
        $fatal(1, "[FAIL] SYS_RESET_IDLE mismatch");
    end
        $display("[PASS] SYS_RESET_IDLE");
    
reset_n = 1'b1;
stage = "SYS_INIT";
wait (spi_init_done === 1'b1);
wait (led_init_done === 1'b1);
if (led_error !== 1'b0) begin
    $fatal(1, "[FAIL] SYS_INIT: led_error asserted unexpectedly!");
end
$display("[PASS] SYS_INIT (I2C MPU6050 & MAX7219 initialized)");

// 3. SYS_E2E_FLOW: Kiểm tra luồng xuyên suốt I2C -> UART + LED với 3 vị trí
stage = "SYS_E2E_CENTER";
check_e2e_sample(16'sd0, 16'sd0, 16'sh1234, 64'h0000_0000_0800_0000);
$display("[PASS] SYS_E2E_CENTER -> UART & LED (4,4) matched");

stage = "SYS_E2E_TOP_LEFT";
set_slave_accel(-16'sd32768, 16'sd32767, 16'sh5678);
check_e2e_sample(-16'sd32768, 16'sd32767, 16'sh5678, 64'h8000_0000_0000_0000);
$display("[PASS] SYS_E2E_TOP_LEFT -> UART & LED (0,0) matched");

stage = "SYS_E2E_BOTTOM_RIGHT";
set_slave_accel(16'sd32767, -16'sd32768, -16'sd100);
check_e2e_sample(16'sd32767, -16'sd32768, -16'sd100, 64'h0000_0000_0000_0001);
$display("[PASS] SYS_E2E_BOTTOM_RIGHT -> UART & LED (7,7) matched");

stage = "SYS_NACK_ERROR";
inject_nack = 1'b1;
wait (led_error === 1'b1);
$display("[PASS] SYS_NACK_ERROR -> led_error asserted cleanly");

$display("[SUMMARY] PASS all mpu6050_top system testcases!");
$finish;
end
endmodule





