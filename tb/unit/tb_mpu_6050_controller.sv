`timescale 1ns/1ps

module tb_mpu();
    reg clk   = 1'b0;
    reg reset_n = 1'b0;

    wire       cmd_start, cmd_stop, cmd_write, cmd_read, ack_in;
    wire [7:0] i2c_data_in;
    reg  [7:0] i2c_data_out  = 8'h00;
    reg        i2c_done_tick = 1'b0;
    reg        i2c_ack_error = 1'b0;

    wire        init_done, error_flag, data_valid;
    wire [15:0] accel_x, accel_y, accel_z;

    mpu6050_controller #(.SAMPLE_TIMER_MAX(50)) dut (
        .*
    );

    always #10 clk = ~clk;

    reg [7:0] raw_bytes [0:5];
    integer   byte_idx = 0;
    reg       is_read  = 1'b0;

    task automatic gen_and_show_random_accel();
        integer idx;
        begin
            for (idx = 0; idx < 6; idx = idx + 1) begin
                raw_bytes[idx] = 8'($urandom_range(255, 0));
            end
            $display("  [Trans] Data Injected: X=%04h, Y=%04h, Z=%04h",
                     {raw_bytes[0], raw_bytes[1]},
                     {raw_bytes[2], raw_bytes[3]},
                     {raw_bytes[4], raw_bytes[5]});
        end
    endtask

    initial begin
        #500_000;
        $fatal(1, "[FAIL] Timeout in tb_mpu!");
    end

    always @(posedge clk) begin
        if (cmd_start || cmd_write || cmd_read || cmd_stop) begin
            // Chốt loại lệnh ngay tại xung kích hoạt trước khi tạo trễ
            is_read = cmd_read;
            repeat (4) @(posedge clk);

            if (is_read) begin
                i2c_data_out <= raw_bytes[byte_idx];
                if (byte_idx < 5) byte_idx = byte_idx + 1;
                else byte_idx = 0;
            end

            i2c_done_tick <= 1'b1;
            @(posedge clk);
            i2c_done_tick <= 1'b0;
        end
    end

    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, tb_mpu);

        $display("\n==================================================");
        $display("   BAT DAU CHAY DV TESTBENCH CHO MPU6050 FSM");
        $display("==================================================");

        // TEST CASE 1: Khởi động hệ thống (Reset -> Init Sequence)
        #45 reset_n = 1'b1;
        $display("[%0t] TEST 1: Tha reset, cho INIT hoan thanh...", $time);

        wait (init_done === 1'b1);
        $display("[%0t] -> PASS: He thong da INIT xong!", $time);

        // TEST CASE 2: Đọc định kỳ 3 chu kỳ với dữ liệu ngẫu nhiên
        for (int i = 1; i <= 3; i = i + 1) begin
            $display("\n[%0t] TEST 2.%0d: Bat dau chu ky doc moi...", $time, i);
            gen_and_show_random_accel();

            wait (data_valid === 1'b1);

            if (accel_x !== {raw_bytes[0], raw_bytes[1]} ||
                accel_y !== {raw_bytes[2], raw_bytes[3]} ||
                accel_z !== {raw_bytes[4], raw_bytes[5]}) begin
                $fatal(1, "[FAIL] t=%0t Du lieu bi sai lech! Got X=%04h Y=%04h Z=%04h",
                       $time, accel_x, accel_y, accel_z);
            end else begin
                $display("[%0t] -> PASS: Du lieu khop hoan toan!", $time);
            end

            @(negedge data_valid);
        end

        // TEST CASE 3: Giả lập lỗi NACK (ACK Error)
        $display("\n[%0t] TEST 3: Gia lap loi I2C NACK (ACK Error)...", $time);
        @(posedge clk);
        i2c_ack_error = 1'b1;

        wait (error_flag === 1'b1);
        $display("[%0t] -> PASS: FSM da nhay vao trang thai ERROR thanh cong!", $time);

        $display("\n==================================================");
        $display("[SUMMARY] PASS all mpu6050_controller testcases!");
        $display("==================================================\n");
        #100 $finish;
    end
endmodule