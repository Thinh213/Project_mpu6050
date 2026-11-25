`timescale 1ns/1ps

module tb_uart_tx ();
    localparam integer CLK_FREQ     = 50_000_000;
    localparam integer BAUD_RATE    = 115_200;
    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam integer TIMEOUT_NS   = 5_000_000;

    reg       clk      = 1'b0;
    reg       reset_n  = 1'b0;
    reg [7:0] tx_data  = 8'h00;
    reg       tx_start = 1'b0;

    wire      tx_out;
    wire      tx_busy;
    wire      tx_done;

    string    stage = "RESET_IDLE";
    reg [7:0] rand_byte;
    integer   k;
    integer   tx_done_count = 0;

    uart_tx #(
        .CLK_FREQ (CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .*
    );

    always #10 clk = ~clk;

    initial begin
        #TIMEOUT_NS;
        $fatal(1, "[FAIL] t=%0t Timeout at stage: %s", $time, stage);
    end

    // =========================================================================
    // MONITOR NGẦM: Ép tx_done chỉ được phép lên 1 trong ĐÚNG 1 chu kỳ clock
    // =========================================================================
    always @(negedge clk) begin
        if (reset_n && tx_done === 1'b1) begin
            tx_done_count = tx_done_count + 1;
            @(negedge clk);
            if (tx_done !== 1'b0) begin
                $fatal(1, "[FAIL] t=%0t tx_done stayed high for > 1 clock cycle!", $time);
            end
        end
    end

    task automatic send_uart_byte (
        input [7:0] data_in
    );
        begin
            @(negedge clk);
            tx_data  = data_in;
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;
        end
    endtask

    task automatic expect_uart_frame (
        input [7:0] expected_byte
    );
        reg [7:0] captured_byte;
        integer i;
        begin
            @(negedge tx_out);
            repeat (CLKS_PER_BIT / 2) @(posedge clk);
            if (tx_out !== 1'b0) begin
                $fatal(1, "[FAIL] t=%0t Start bit is not 0 but %b", $time, tx_out);
            end

            for (i = 0; i < 8; i = i + 1) begin
                repeat (CLKS_PER_BIT) @(posedge clk);
                captured_byte[i] = tx_out;
            end

            repeat (CLKS_PER_BIT) @(posedge clk);
            if (tx_out !== 1'b1) begin
                $fatal(1, "[FAIL] t=%0t Stop bit is not 1 but %b", $time, tx_out);
            end else if (captured_byte !== expected_byte) begin
                $fatal(1, "[FAIL] t=%0t Expected: 0x%02h, Captured: 0x%02h", $time, expected_byte, captured_byte);
            end
        end
    endtask

    // =========================================================================
    // TASK KIỂM TRA SỐ LƯỢNG XUNG tx_done SAU MỖI FRAME
    // =========================================================================
    task automatic wait_and_check_done();
        begin
            wait (tx_busy === 1'b0);
            // Đợi thêm 2 cạnh xuống clock để bắt trọn xung tx_done kể cả khi RTL phát trễ 1 nhịp so với tx_busy
            repeat (2) @(negedge clk);
            if (tx_done_count !== 1) begin
                $fatal(1, "[FAIL] t=%0t stage=%s expected exactly 1 tx_done pulse, got %0d",
                       $time, stage, tx_done_count);
            end
            tx_done_count = 0;
        end
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 0);

        // 1. Kiểm tra trạng thái nghỉ sau Reset
        repeat (5) @(negedge clk);
        reset_n = 1'b1;
        @(negedge clk);
        if (tx_out !== 1'b1 || tx_busy !== 1'b0 || tx_done !== 1'b0) begin
            $fatal(1, "[FAIL] RESET_IDLE: tx_out=%b, tx_busy=%b, tx_done=%b", tx_out, tx_busy, tx_done);
        end
        $display("[PASS] RESET_IDLE");

        // 2. Truyền đơn lẻ (0xA3)
        stage = "SINGLE_BYTE";
        tx_done_count = 0;
        fork
            send_uart_byte(8'hA3);
            expect_uart_frame(8'hA3);
        join
        wait_and_check_done();
        $display("[PASS] SINGLE_BYTE (0xA3 + 1-cycle tx_done)");

        // 3. Dữ liệu biên (0x00 và 0xFF)
        stage = "CORNER_BYTE";
        fork
            send_uart_byte(8'h00);
            expect_uart_frame(8'h00);
        join
        wait_and_check_done();

        fork
            send_uart_byte(8'hFF);
            expect_uart_frame(8'hFF);
        join
        wait_and_check_done();
        $display("[PASS] CORNER_BYTE (0x00 & 0xFF + 1-cycle tx_done)");

        // 4. Chống ghi đè khi đang truyền (BUSY_IGNORE)
        stage = "BUSY_IGNORE";
        fork
            send_uart_byte(8'h55);
            begin
                wait (tx_busy === 1'b1);
                repeat (10) @(posedge clk);
                send_uart_byte(8'hFF);
            end
            expect_uart_frame(8'h55);
        join
        wait_and_check_done();
        $display("[PASS] BUSY_IGNORE (Ignored 0xFF & single tx_done)");

        // 5. Truyền liên tục 5 byte ngẫu nhiên (BACK_TO_BACK)
        stage = "BACK_TO_BACK";
        for (k = 0; k < 5; k = k + 1) begin
            rand_byte = 8'($urandom_range(255, 0));
            fork
                send_uart_byte(rand_byte);
                expect_uart_frame(rand_byte);
            join
            wait_and_check_done();
        end
        $display("[PASS] BACK_TO_BACK (5 random frames + 5 pulses)");

        $display("[SUMMARY] PASS all UART TX & tx_done pulse testcases!");
        $finish;
    end

endmodule