module i2c (
    input  wire       clk,
    input  wire       reset_n,

    input  wire       cmd_start,
    input  wire       cmd_stop,
    input  wire       cmd_write,
    input  wire       cmd_read,
    input  wire       ack_in,      // 0 = ACK, 1 = NACK khi doc
    input  wire [7:0] data_in,

    output reg  [7:0] data_out,
    output reg        busy,
    output reg        ack_error,
    output reg        done_tick,

    output reg        scl,
    inout  wire       sda
);

    // SDA open-drain: keo xuong 0 hoac nha cho pull-up.
    reg sda_out;
    reg sda_oe;
    assign sda = (sda_oe && (sda_out == 1'b0)) ? 1'b0 : 1'bz;
    wire sda_in = sda;

    localparam [2:0] IDLE             = 3'b000;
    localparam [2:0] STATE_START      = 3'b001;
    localparam [2:0] STATE_WRITE      = 3'b010;
    localparam [2:0] STATE_READ_ACK   = 3'b011;
    localparam [2:0] STATE_READ       = 3'b100;
    localparam [2:0] STATE_SEND_ACK   = 3'b101;
    localparam [2:0] STATE_STOP       = 3'b110;
    localparam [2:0] STATE_START_HOLD = 3'b111;

    reg [2:0] state;
    reg [2:0] bit_cnt;

    // 50 MHz / 100 kHz = 500 clock. Moi pha dai 125 clock.
    reg [6:0] clk_cnt;
    reg [1:0] phase;
    wire phase_tick = (state != IDLE) && (clk_cnt == 7'd124);

    // FSM xu ly pha hien tai tai canh clock co phase_tick = 1.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            clk_cnt <= 7'd0;
            phase   <= 2'b00;
        end else if (state == IDLE) begin
            clk_cnt <= 7'd0;
            phase   <= 2'b00;
        end else if (phase_tick) begin
            clk_cnt <= 7'd0;
            phase   <= phase + 2'd1;
        end else begin
            clk_cnt <= clk_cnt + 7'd1;
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state     <= IDLE;
            bit_cnt   <= 3'd0;
            scl       <= 1'b1;
            sda_out   <= 1'b1;
            sda_oe    <= 1'b0;
            ack_error <= 1'b0;
            done_tick <= 1'b0;
            busy      <= 1'b0;
            data_out  <= 8'd0;
        end else begin
            done_tick <= 1'b0;

            case (state)
                IDLE: begin
                    // Giu nguyen SDA/SCL trong khi cho lenh tiep theo.
                    busy <= 1'b0;

                    if (cmd_start) begin
                        busy  <= 1'b1;
                        state <= STATE_START;
                    end else if (cmd_write) begin
                        busy    <= 1'b1;
                        bit_cnt <= 3'd7;
                        state   <= STATE_WRITE;
                    end else if (cmd_read) begin
                        busy    <= 1'b1;
                        bit_cnt <= 3'd7;
                        state   <= STATE_READ;
                    end else if (cmd_stop) begin
                        busy  <= 1'b1;
                        state <= STATE_STOP;
                    end
                end

                STATE_START: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: sda_oe <= 1'b0;
                            2'b01: scl    <= 1'b1;
                            2'b11: begin
                                // SDA xuong sau khi SCL da cao 5 us.
                                sda_out <= 1'b0;
                                sda_oe  <= 1'b1;
                                state   <= STATE_START_HOLD;
                            end
                        endcase
                    end
                end

                STATE_START_HOLD: begin
                    if (phase_tick && (phase == 2'b01)) begin
                        // Giu dieu kien START 5 us truoc khi ha SCL.
                        scl       <= 1'b0;
                        done_tick <= 1'b1;
                        state     <= IDLE;
                    end
                end

                STATE_WRITE: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: begin
                                scl     <= 1'b0;
                                sda_out <= data_in[bit_cnt];
                                sda_oe  <= 1'b1;
                            end
                            2'b01, 2'b10: scl <= 1'b1;
                            2'b11: begin
                                scl <= 1'b0;
                                if (bit_cnt != 3'd0)
                                    bit_cnt <= bit_cnt - 3'd1;
                                else
                                    state <= STATE_READ_ACK;
                            end
                        endcase
                    end
                end

                STATE_READ_ACK: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: begin
                                scl    <= 1'b0;
                                sda_oe <= 1'b0;
                            end
                            2'b01: scl <= 1'b1;
                            2'b10: ack_error <= sda_in;
                            2'b11: begin
                                scl       <= 1'b0;
                                done_tick <= 1'b1;
                                state     <= IDLE;
                            end
                        endcase
                    end
                end

                STATE_READ: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: begin
                                scl    <= 1'b0;
                                sda_oe <= 1'b0;
                            end
                            2'b01: scl <= 1'b1;
                            2'b10: data_out[bit_cnt] <= sda_in;
                            2'b11: begin
                                scl <= 1'b0;
                                if (bit_cnt != 3'd0)
                                    bit_cnt <= bit_cnt - 3'd1;
                                else
                                    state <= STATE_SEND_ACK;
                            end
                        endcase
                    end
                end

                STATE_SEND_ACK: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: begin
                                scl     <= 1'b0;
                                sda_out <= ack_in;
                                sda_oe  <= 1'b1;
                            end
                            2'b01, 2'b10: scl <= 1'b1;
                            2'b11: begin
                                scl       <= 1'b0;
                                done_tick <= 1'b1;
                                state     <= IDLE;
                            end
                        endcase
                    end
                end

                STATE_STOP: begin
                    if (phase_tick) begin
                        case (phase)
                            2'b00: begin
                                scl     <= 1'b0;
                                sda_out <= 1'b0;
                                sda_oe  <= 1'b1;
                            end
                            2'b01: scl <= 1'b1;
                            2'b11: begin
                                // Nha SDA sau khi SCL da cao 5 us.
                                sda_oe    <= 1'b0;
                                done_tick <= 1'b1;
                                state     <= IDLE;
                            end
                        endcase
                    end
                end
            endcase
        end
    end
endmodule