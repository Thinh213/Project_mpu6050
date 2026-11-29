module uart_tx #(
    parameter CLK_FREQ  = 50_000_000,
    parameter BAUD_RATE = 115_200
)(
    input  wire       clk,
    input  wire       reset_n,
    input  wire [7:0] tx_data,   
    input  wire       tx_start,  
    output reg        tx_out,    
    output reg        tx_busy,   
    output reg        tx_done    
);

    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    localparam S_IDLE  = 2'd0;
    localparam S_START = 2'd1;
    localparam S_DATA  = 2'd2;
    localparam S_STOP  = 2'd3;

    reg [1:0]  state;
    reg [8:0] clk_cnt;
    reg [2:0]  bit_index;
    reg [7:0]  tx_shift;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state     <= S_IDLE;
            clk_cnt   <= 9'd0;
            bit_index <= 3'd0;
            tx_shift  <= 8'd0;
            tx_out    <= 1'b1;     
            tx_busy   <= 1'b0;
            tx_done   <= 1'b0;
        end else begin
            tx_done <= 1'b0; 

            case (state)
                S_IDLE: begin
                    tx_out    <= 1'b1;
                    clk_cnt   <= 9'd0;
                    bit_index <= 3'd0;
                    if (tx_start) begin
                        tx_shift <= tx_data;
                        tx_busy  <= 1'b1;
                        state    <= S_START;
                    end else begin
                        tx_busy  <= 1'b0;
                    end
                end

                S_START: begin
                    tx_out <= 1'b0; 
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 9'd0;
                        state   <= S_DATA;   
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_DATA: begin
                    tx_out <= tx_shift[0]; 
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt  <= 9'd0;
                        tx_shift <= {1'b0, tx_shift[7:1]}; 
                        if (bit_index == 3'd7) begin
                            state <= S_STOP;
                        end else begin
                            bit_index <= bit_index + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                S_STOP: begin
                    tx_out <= 1'b1; 
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 9'd0;
                        tx_busy <= 1'b0;
                        tx_done <= 1'b1; 
                        state   <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
