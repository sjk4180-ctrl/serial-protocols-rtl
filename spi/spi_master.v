`timescale 1ns / 1ps

module spi_master (
    input  wire       clk,
    input  wire       rst_n,
    //internal signals
    input  wire [7:0] clk_div,
    input  wire       start,
    input  wire [7:0] tx_data,
    output wire [7:0] rx_data,
    output wire       busy,
    output wire       done,
    //external signals
    input  wire       miso,
    output wire       mosi,
    output wire       sclk,
    output wire       ss_n

);

    localparam IDLE = 0, START = 1, DATA = 2, STOP = 3;
    reg [1:0] state;


    reg sclk_r, busy_r, done_r, mosi_r, ss_r;
    reg [7:0] tx_shift_reg, rx_shift_reg;
    reg [7:0] rx_data_r;
    reg [2:0] bit_cnt;
    reg half_tick;
    reg step;
    reg [7:0] half_tick_cnt, clk_div_r;


    assign sclk    = sclk_r;
    assign busy    = busy_r;
    assign done    = done_r;
    assign ss_n    = ss_r;
    assign mosi    = mosi_r;
    assign rx_data = rx_data_r;


    //clk divider
    //SCLK = sysclk / (2 * (clk_div+ 1 ))
    //clk_div = (sysclk/ SCLK) / 2 - 1
    //SCLK = 1Mbps -> SCLK = 100_000_000/(2 * (49 + 1))
    //clk_div = 49 -> SCKL = 1Mbps
    always @(posedge clk, negedge rst_n) begin
        if (!rst_n) begin
            half_tick     <= 1'b0;
            half_tick_cnt <= 0;
        end else begin
            if (state == DATA) begin
                if (half_tick_cnt == clk_div_r) begin
                    half_tick_cnt <= 0;
                    half_tick     <= 1'b1;
                end else begin
                    half_tick_cnt <= half_tick_cnt + 1;
                    half_tick     <= 1'b0;
                end
            end else begin
                half_tick     <= 1'b0;
                half_tick_cnt <= 0;
            end
        end
    end




    always @(posedge clk, negedge rst_n) begin
        if (!rst_n) begin
            state        <= IDLE;
            sclk_r       <= 1'b0;
            mosi_r       <= 1'b1;
            ss_r         <= 1'b1;
            busy_r       <= 1'b0;
            done_r       <= 1'b0;
            tx_shift_reg <= 0;
            rx_shift_reg <= 0;
            bit_cnt      <= 0;
            step         <= 1'b0;
            clk_div_r    <= 0;
            rx_data_r    <= 0;
        end else begin
            case (state)
                IDLE: begin
                    sclk_r <= 1'b0;
                    mosi_r <= 1'b1;
                    ss_r   <= 1'b1;
                    busy_r <= 1'b0;
                    done_r <= 1'b0;
                    if (start) begin
                        state        <= START;
                        clk_div_r    <= clk_div;
                        tx_shift_reg <= tx_data;
                        busy_r       <= 1'b1;
                        ss_r         <= 1'b0;
                        bit_cnt      <= 0;
                        step         <= 1'b0;
                    end
                end
                START: begin
                    state <= DATA;
                    mosi_r <= tx_shift_reg[7];
                    tx_shift_reg <= {tx_shift_reg[6:0], 1'b0};
                end
                DATA: begin
                    if (half_tick) begin
                        sclk_r <= ~sclk_r;
                        if (step == 1'b0) begin  //receive section
                            step <= 1'b1;
                            rx_shift_reg <= {rx_shift_reg[6:0], miso};
                        end else begin  //transmit section
                            step <= 1'b0;
                            if (bit_cnt < 7) begin
                                mosi_r <= tx_shift_reg[7];
                                tx_shift_reg <= {tx_shift_reg[6:0], 1'b0};
                            end
                            if (bit_cnt == 7) begin
                                state <= STOP;
                                rx_data_r <= rx_shift_reg;
                            end else begin
                                bit_cnt <= bit_cnt + 1;
                            end
                        end
                    end
                end

                STOP: begin
                    state  <= IDLE;
                    ss_r   <= 1'b1;
                    sclk_r <= 1'b0;
                    done_r <= 1'b1;
                    busy_r <= 1'b0;
                    mosi_r <= 1'b1;
                end
                default: begin
                    state <= IDLE;

                end
            endcase
        end
    end



endmodule


