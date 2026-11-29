`timescale 1ns/1ps

module tb_i2c ();

    parameter integer TEST_LEVEL = 3;
    localparam integer TIMEOUT_NS = 2_000_000;
    localparam [7:0] TX_BYTE = 8'hAB;

    reg clk = 1'b0;
    reg reset_n = 1'b0;
    reg cmd_start = 1'b0;
    reg cmd_stop = 1'b0;
    reg cmd_write = 1'b0;
    reg cmd_read = 1'b0;
    reg ack_in = 1'b0;
    reg [7:0] data_in = 8'h00;
    wire [7:0] data_out;
    wire done_tick, ack_error;
    wire busy;

 
    tri1 sda, scl;
    reg slave_pull_sda_low = 1'b0;
    assign sda = slave_pull_sda_low ? 1'b0 : 1'bz;

    i2c dut (
        .*
    );

    string stage = "RESET_IDLE";
    reg ack_err;
    reg [7:0] rx_byte;

 
    bit monitor_enable = 1'b0;
    integer start_count = 0;
    integer stop_count  = 0;

    always #10 clk = ~clk;

    initial begin
        #TIMEOUT_NS;
        $fatal(1, "[FAIL] t=%0t timeout at stage %s", $time, stage);
    end

    always @(negedge sda) begin
        if (monitor_enable && scl === 1'b1) begin
            start_count = start_count + 1;
        end
    end

    always @(posedge sda) begin
        if (monitor_enable && scl === 1'b1) begin
            stop_count = stop_count + 1;
        end
    end

    task automatic issue_cmd (
        input reg start_cmd, stop_cmd, write_cmd, read_cmd, ack_val,
        input [7:0] tx_byte
    );
        begin
            @(negedge clk);
            cmd_start = start_cmd;
            cmd_stop  = stop_cmd;
            cmd_write = write_cmd;
            cmd_read  = read_cmd;
            ack_in    = ack_val;
            data_in   = tx_byte;
            @(negedge clk);
            cmd_start = 1'b0;
            cmd_stop  = 1'b0;
            cmd_write = 1'b0;
            cmd_read  = 1'b0;
        end
    endtask

    task automatic wait_done (
        output reg err_out,
        output reg [7:0] data_captured
    );
        begin
            @(posedge clk);
            while (done_tick !== 1'b1) begin
                @(posedge clk);
            end
            err_out       = ack_error;
            data_captured = data_out;
        end
    endtask

    task automatic expect_start ();
        begin
            @(negedge sda);
            if (scl !== 1'b1) begin
                $fatal(1, "[FAIL] t=%0t START invalid: SCL is not 1 when SDA falls (SCL=%b)", $time, scl);
            end
        end
    endtask

    task automatic expect_stop ();
        begin
            @(posedge sda);
            if (scl !== 1'b1) begin
                $fatal(1, "[FAIL] t=%0t STOP invalid: SCL is not 1 when SDA rises (SCL=%b)", $time, scl);
            end
        end
    endtask

    task automatic receive_byte (
        input [7:0] expected_byte,
        input reg send_ack
    );
        reg [7:0] received_byte;
        integer i;
        begin
            for (i = 7; i >= 0; i = i - 1) begin
                @(posedge scl);
                received_byte[i] = sda;
            end

            if (received_byte !== expected_byte) begin
                $fatal(1, "[FAIL] t=%0t I2C WRITE mismatch: expected=0x%02h, got=0x%02h",
                       $time, expected_byte, received_byte);
            end

            @(negedge scl);
            slave_pull_sda_low <= send_ack;

            @(posedge scl);
            if (send_ack && sda !== 1'b0) begin
                $fatal(1, "[FAIL] t=%0t I2C ACK error: expected SDA=0 on 9th SCL, got %b", $time, sda);
            end
            if (!send_ack && sda !== 1'b1) begin
                $fatal(1, "[FAIL] t=%0t I2C NACK error: expected SDA=1 on 9th SCL, got %b", $time, sda);
            end

            @(negedge scl);
            slave_pull_sda_low <= 1'b0;
        end
    endtask

    task automatic send_byte_and_check_ack (
        input [7:0] byte_to_send,
        input reg expected_master_ack_sda
    );
        integer i;
        begin
            slave_pull_sda_low <= ~byte_to_send[7];
            @(posedge scl);

            for (i = 6; i >= 0; i = i - 1) begin
                @(negedge scl);
                slave_pull_sda_low <= ~byte_to_send[i];
                @(posedge scl);
            end

            @(negedge scl);
            slave_pull_sda_low <= 1'b0;

            @(posedge scl);
            if (sda !== expected_master_ack_sda) begin
                $fatal(1, "[FAIL] t=%0t I2C READ Master ACK mismatch: expected SDA=%b, got SDA=%b",
                       $time, expected_master_ack_sda, sda);
            end

            @(negedge scl);
        end
    endtask

    initial begin
        $timeformat(-9, 0, " ns", 0);
        repeat (3) @(negedge clk);
        reset_n = 1'b1;
        @(negedge clk);

        // LEVEL 0: Trạng thái nghỉ sau Reset
        if (sda !== 1'b1 || scl !== 1'b1) begin
            $fatal(1, "[FAIL] RESET_IDLE SDA=%b SCL=%b", sda, scl);
        end
        $display("[PASS] RESET_IDLE");

        if (TEST_LEVEL >= 1) begin
            stage = "START";
            fork
                expect_start();
                issue_cmd(1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join
            $display("[PASS] START");

            if (TEST_LEVEL >= 2) begin
                stage = "WRITE_ACK";
                fork
                    issue_cmd(1'b0, 1'b0, 1'b1, 1'b0, 1'b0, TX_BYTE);
                    receive_byte(TX_BYTE, 1'b1);
                    wait_done(ack_err, rx_byte);
                join
                if (ack_err !== 1'b0) begin
                    $fatal(1, "[FAIL] WRITE_ACK expected ack_error=0 actual=%b", ack_err);
                end
                $display("[PASS] WRITE_ACK byte=0x%02h", TX_BYTE);
            end

            stage = "STOP";
            fork
                expect_stop();
                issue_cmd(1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join
            @(negedge clk);
            if (sda !== 1'b1 || scl !== 1'b1) begin
                $fatal(1, "[FAIL] STOP_IDLE SDA=%b SCL=%b", sda, scl);
            end
            $display("[PASS] STOP");
        end


        if (TEST_LEVEL >= 3) begin
            stage = "CASE1_WRITE_NACK";
            fork
                expect_start();
                issue_cmd(1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join

            fork
                issue_cmd(1'b0, 1'b0, 1'b1, 1'b0, 1'b0, TX_BYTE);
                receive_byte(TX_BYTE, 1'b0); 
                wait_done(ack_err, rx_byte);
            join
            if (ack_err !== 1'b1) begin
                $fatal(1, "[FAIL] CASE1_WRITE_NACK expected ack_error=1, got %b", ack_err);
            end

            fork
                expect_stop();
                issue_cmd(1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join
            $display("[PASS] CASE 1: WRITE_NACK (ack_error=1 verified)");

      
            stage = "CASE2_READ_2_BYTES";
            fork
                expect_start();
                issue_cmd(1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join

        
            fork
                issue_cmd(1'b0, 1'b0, 1'b0, 1'b1, 1'b0, 8'h00);
                send_byte_and_check_ack(8'h96, 1'b0);
                wait_done(ack_err, rx_byte);
            join
            if (rx_byte !== 8'h96) begin
                $fatal(1, "[FAIL] CASE2 Byte 1 mismatch: expected=0x96, got=0x%02h", rx_byte);
            end

       
            fork
                issue_cmd(1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 8'h00);
                send_byte_and_check_ack(8'h2D, 1'b1);
                wait_done(ack_err, rx_byte);
            join
            if (rx_byte !== 8'h2D) begin
                $fatal(1, "[FAIL] CASE2 Byte 2 mismatch: expected=0x2D, got=0x%02h", rx_byte);
            end

            fork
                expect_stop();
                issue_cmd(1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join
            $display("[PASS] CASE 2: READ_2_BYTES (0x96 ACK -> 0x2D NACK verified)");

            stage = "CASE3_MPU6050_REPEATED_START";
            start_count    = 0;
            stop_count     = 0;
            monitor_enable = 1'b1;

  
            fork
                expect_start();
                issue_cmd(1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join

       
            fork
                issue_cmd(1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 8'hD0);
                receive_byte(8'hD0, 1'b1);
                wait_done(ack_err, rx_byte);
            join
            if (ack_err !== 1'b0) $fatal(1, "[FAIL] CASE3 Write 0xD0 NACKed");

     
            fork
                issue_cmd(1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 8'h3B);
                receive_byte(8'h3B, 1'b1);
                wait_done(ack_err, rx_byte);
            join
            if (ack_err !== 1'b0) $fatal(1, "[FAIL] CASE3 Write 0x3B NACKed");

    
            fork
                expect_start();
                issue_cmd(1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join

       
            fork
                issue_cmd(1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 8'hD1);
                receive_byte(8'hD1, 1'b1);
                wait_done(ack_err, rx_byte);
            join
            if (ack_err !== 1'b0) $fatal(1, "[FAIL] CASE3 Write 0xD1 NACKed");

      
            fork
                issue_cmd(1'b0, 1'b0, 1'b0, 1'b1, 1'b1, 8'h00);
                send_byte_and_check_ack(8'h5A, 1'b1);
                wait_done(ack_err, rx_byte);
            join
            if (rx_byte !== 8'h5A) $fatal(1, "[FAIL] CASE3 Read data mismatch: expected=0x5A, got=0x%02h", rx_byte);

   
            fork
                expect_stop();
                issue_cmd(1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 8'h00);
                wait_done(ack_err, rx_byte);
            join

            @(negedge clk);
            monitor_enable = 1'b0;

            if (start_count !== 2 || stop_count !== 1) begin
                $fatal(1, "[FAIL] CASE3 Repeated START protocol error: expected 2 START & 1 STOP, got %0d START & %0d STOP",
                       start_count, stop_count);
            end
            $display("[PASS] CASE 3: MPU6050_REPEATED_START (starts=%0d, stops=%0d, rx=0x%02h)",
                     start_count, stop_count, rx_byte);
        end

        $display("[SUMMARY] PASS level=%0d (All I2C PHY & MPU6050 bus sequences verified)", TEST_LEVEL);
        $finish;
    end

endmodule