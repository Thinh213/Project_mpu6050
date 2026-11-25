`timescale 1ns/1ps

// ---------------------------------------------------------
// 1. CLASS: Giao dịch I2C (Transaction) - Tư duy DV
// Tạo một lớp chứa dữ liệu để dễ dàng sinh ngẫu nhiên
// ---------------------------------------------------------
class I2cTransaction;
    rand bit [7:0] raw_bytes [6]; // 6 byte dữ liệu ngẫu nhiên từ MPU6050
    
    // Ràng buộc (Constraint): Đảm bảo dữ liệu không quá dị thường nếu cần
    constraint c_data { foreach(raw_bytes[i]) raw_bytes[i] inside {[0:255]}; }
    
    function void display();
        $display("  [Trans] Data Injected: X=%04h, Y=%04h, Z=%04h", 
                 {raw_bytes[0], raw_bytes[1]},
                 {raw_bytes[2], raw_bytes[3]},
                 {raw_bytes[4], raw_bytes[5]});
    endfunction
endclass

// ---------------------------------------------------------
// 2. MODULE TESTBENCH CHÍNH
// ---------------------------------------------------------
module tb_mpu();
    reg clk;
    reg reset_n;
    
    // Khai báo kết nối DUT
    wire cmd_start, cmd_stop, cmd_write, cmd_read, ack_in;
    wire [7:0] i2c_data_in;
    reg [7:0] i2c_data_out;
    reg i2c_done_tick;
    reg i2c_ack_error;
    
    wire init_done, error_flag, data_valid;
    wire [15:0] accel_x, accel_y, accel_z;

    // Khởi tạo DUT (Device Under Test) - Tốc độ mô phỏng nhanh
    mpu6050_controller #(.SAMPLE_TIMER_MAX(50)) dut (
        .* // Kỹ thuật kết nối tự động của SV (auto port map)
    );

    // Xung nhịp 50MHz
    always #10 clk = ~clk;

    // Đối tượng Transaction
    I2cTransaction tr;
    int byte_idx = 0; // Biến đếm số byte đã gửi

    // ---------------------------------------------------------
    // 3. KHỐI GIẢ LẬP I2C SLAVE (MOCK MODEL)
    // ---------------------------------------------------------
    always @(posedge clk) begin
        if (cmd_start || cmd_write || cmd_read || cmd_stop) begin
            // Giả lập độ trễ vật lý của I2C
            repeat(4) @(posedge clk);
            
            // Nếu là lệnh READ, bơm dữ liệu ngẫu nhiên từ Transaction vào DUT
            if (cmd_read) begin
                i2c_data_out <= tr.raw_bytes[byte_idx];
                if (byte_idx < 5) byte_idx++;
                else byte_idx = 0; // Reset sau khi gửi đủ 6 byte
            end
            
            i2c_done_tick <= 1'b1;
            @(posedge clk);
            i2c_done_tick <= 1'b0;
        end
    end

    // ---------------------------------------------------------
    // 4. KỊCH BẢN KIỂM CHỨNG (TEST SCENARIOS)
    // ---------------------------------------------------------
    initial begin
        // Thiết lập file xuất waveform
        $dumpfile("dump.vcd");
        $dumpvars(0, tb_mpu);
        
        // Khởi tạo
        clk = 0; reset_n = 0; i2c_done_tick = 0; i2c_ack_error = 0; i2c_data_out = 0;
        tr = new();
        
        $display("\n==================================================");
        $display("   BẮT ĐẦU CHẠY DV TESTBENCH CHO MPU6050 FSM");
        $display("==================================================");

        // TEST CASE 1: Khởi động hệ thống (Reset)
        #45 reset_n = 1;
        $display("[%0t] TEST 1: Thả reset, chờ INIT hoàn thành...", $time);
        
        // Chờ đến khi cờ init_done bật lên
        wait(init_done == 1'b1);
        $display("[%0t] -> PASS: Hệ thống đã INIT xong!", $time);

        // TEST CASE 2: Kiểm tra chức năng đọc định kỳ với Dữ Liệu Ngẫu Nhiên
        for (int i = 1; i <= 3; i++) begin
            $display("\n[%0t] TEST 2.%0d: Bắt đầu chu kỳ đọc mới...", $time, i);
            
            // Sinh dữ liệu ngẫu nhiên cho chu kỳ này
            assert(tr.randomize()) else $fatal("Randomization failed!");
            tr.display();
            
            // Chờ FSM đọc xong 1 mẫu dữ liệu
            wait(data_valid == 1'b1);
            
            // Tự động kiểm tra (Self-Checking Scoreboard thu nhỏ)
            if (accel_x == {tr.raw_bytes[0], tr.raw_bytes[1]} &&
                accel_y == {tr.raw_bytes[2], tr.raw_bytes[3]} &&
                accel_z == {tr.raw_bytes[4], tr.raw_bytes[5]}) begin
                $display("[%0t] -> PASS: Dữ liệu bắt được khớp với dữ liệu giả lập!", $time);
            end else begin
                $error("[%0t] -> FAIL: Dữ liệu bị sai lệch!", $time);
            end
            
            // Tránh vướng lại ở đỉnh xung data_valid
            @(negedge data_valid); 
        end

        // TEST CASE 3: Kiểm tra xử lý lỗi NACK (ACK Error)
        $display("\n[%0t] TEST 3: Giả lập lỗi I2C bị đứt dây (ACK Error)...", $time);
        @(posedge clk);
        i2c_ack_error = 1'b1; // Bật cờ lỗi
        
        wait(error_flag == 1'b1);
        $display("[%0t] -> PASS: FSM đã nhảy vào trạng thái ERROR thành công!", $time);

        $display("\n==================================================");
        $display("   HOÀN THÀNH MÔ PHỎNG!");
        $display("==================================================\n");
        #100 $finish;
    end
endmodule