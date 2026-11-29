module max7219_matrix #(
    parameter integer STEP_DIV = 50
)(
    input wire clk,
    input wire reset_n,
    input wire [63:0] bitmap,

    output reg din,
    output reg cs,
    output reg sclk
);

localparam integer DIV_WIDTH = (STEP_DIV > 1) ? $clog2(STEP_DIV):1;
localparam [DIV_WIDTH-1:0] DIV_LAST = STEP_DIV[DIV_WIDTH-1:0] - 1'b1;
localparam [4:0] FIRST_FRAME_CMD = 5'd14;
localparam [4:0] LAST_FRAME_CMD = 5'd21;

reg [DIV_WIDTH-1:0] clk_div;
reg tick;

always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        clk_div <= {DIV_WIDTH{1'b0}};
    end else if (clk_div == DIV_LAST) begin
        clk_div <= {DIV_WIDTH{1'b0}};
        tick <= 1'b1;
    end else begin
        clk_div <= clk_div + 1;
        tick <= 1'b0;
    end
end

reg [4:0] cmd_index;
reg [5:0] step;
reg [15:0] shift_reg;
reg [55:0] frame_snapshot;
reg [15:0] cmd_data;

always @(*) begin
    case (cmd_index)
    // Cấu hình MAX7219.
    5'd0:  cmd_data = 16'h0C00; // Tắt hiển thị
    5'd1:  cmd_data = 16'h0F00; // Tắt chế độ test
    5'd2:  cmd_data = 16'h0900; // Không giải mã BCD
    5'd3:  cmd_data = 16'h0A03; // Độ sáng = 3
    5'd4:  cmd_data = 16'h0B07; // Dùng đủ 8 hàng
    // Xóa dữ liệu cũ trong 8 hàng.
    5'd5:  cmd_data = 16'h0100;
    5'd6:  cmd_data = 16'h0200;
    5'd7:  cmd_data = 16'h0300;
    5'd8:  cmd_data = 16'h0400;
    5'd9:  cmd_data = 16'h0500;
    5'd10: cmd_data = 16'h0600;
    5'd11: cmd_data = 16'h0700;
    5'd12: cmd_data = 16'h0800;
    // Bật hiển thị sau khi đã cấu hình và xóa.
    5'd13: cmd_data = 16'h0C01;

    // Gửi bitmap của 8 hàng.
    5'd14: cmd_data = {8'h01, bitmap[63:56]};
    5'd15: cmd_data = {8'h02, frame_snapshot[55:48]};
    5'd16: cmd_data = {8'h03, frame_snapshot[47:40]};
    5'd17: cmd_data = {8'h04, frame_snapshot[39:32]};
    5'd18: cmd_data = {8'h05, frame_snapshot[31:24]};
    5'd19: cmd_data = {8'h06, frame_snapshot[23:16]};
    5'd20: cmd_data = {8'h07, frame_snapshot[15:8]};
    5'd21: cmd_data = {8'h08, frame_snapshot[7:0]};
    default: cmd_data = 16'h0000;
    endcase
end

always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        din            <= 1'b0;
        cs             <= 1'b1;
        sclk           <= 1'b0;
        step           <= 6'd0;
        cmd_index        <= 5'd0;
        shift_reg      <= 16'd0;
        frame_snapshot <= 56'd0;
    end else if (tick) begin
        case (step)
        6'd0: begin
            shift_reg <= cmd_data;
            if (cmd_index == FIRST_FRAME_CMD) begin
                frame_snapshot <= bitmap[55:0];
            end
            cs <= 1'b1;
            sclk <= 1'b0;
            step <= 6'd1;
        end
        6'd33: begin
            sclk <= 1'b0;
            cs <= 1'b1;
            step <= 6'd34;
        end
        6'd34: begin
            cs <= 1'b1;
            cmd_index <= (cmd_index < LAST_FRAME_CMD) ? cmd_index + 1: FIRST_FRAME_CMD;
            step <= 6'd0;
        end
        default: begin
            if (step >= 6'd1 && step <= 6'd32) begin
                if (step[0]) begin
                    cs <= 1'b0;
                    sclk <= 1'b0;
                    din <= shift_reg[15];
                end else begin
                    sclk <= 1'b1;
                    shift_reg <= {shift_reg[14:0], 1'b1};
                end
                step <= step + 1;
            end else begin
                step <= 6'd0;
                cs <= 1'b1;
                sclk <= 1'b0;
            end
        end
        endcase
    end
end
endmodule

