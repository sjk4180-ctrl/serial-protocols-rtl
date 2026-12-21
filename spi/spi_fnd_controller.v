`timescale 1ns / 1ps

module spi_fnd_controller (
    input wire clk,
    input wire rst_n,
    input wire sclk,
    input wire mosi,
    input wire ss_n,
    output wire miso,
    output wire [3:0] fnd_com,
    output wire [7:0] fnd_char
);

    wire [7:0] fnd_data;
    wire change;

    spi_slave SPI_S (
        .sclk(sclk),
        .mosi(mosi),
        .ss_n(ss_n),
        .miso(miso),
        .fnd_data(fnd_data),
        .change(change)
    );

    fnd_controller U_FND (
        .clk(clk),
        .rst_n(rst_n),
        .fnd_data(fnd_data),
        .change(change),
        .fnd_com(fnd_com),
        .fnd_char(fnd_char)
    );




endmodule



module spi_slave (
    input  wire       sclk,
    input  wire       mosi,
    input  wire       ss_n,
    output wire       miso,
    output reg  [7:0] fnd_data = 8'd0,
    output reg        change = 1'b0
);

    reg [7:0] shift_reg;
    reg [2:0] bit_cnt;
    reg       bit_temp;

    always @(posedge sclk, posedge ss_n) begin
        if (ss_n) bit_temp <= 1'b0;
        else bit_temp <= mosi;
    end

    always @(negedge sclk, posedge ss_n) begin
        if (ss_n) begin
            bit_cnt   <= 3'd0;
            shift_reg <= 8'd0;
        end else begin
            bit_cnt   <= bit_cnt + 1;
            shift_reg <= {shift_reg[6:0], bit_temp};
        end
    end

    always @(negedge sclk) begin
        if (!ss_n && bit_cnt == 3'd7) begin
            fnd_data <= {shift_reg[6:0], bit_temp};
            change   <= ~change;
        end
    end

    assign miso = 1'b0;

endmodule



module fnd_controller #(
    parameter TIMEOUT  = 100_000,
    parameter SCAN_BIT = 16
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] fnd_data,
    input  wire       change,
    output reg  [3:0] fnd_com,
    output reg  [7:0] fnd_char
);

    reg [2:0] change_sync;

    always @(posedge clk, negedge rst_n) begin
        if (!rst_n) change_sync <= 3'b000;
        else change_sync <= {change_sync[1:0], change};
    end

    wire new_data = change_sync[2] ^ change_sync[1];

    localparam WAIT_COM = 1'b0, WAIT_CHAR = 1'b1;

    reg        state;
    reg [ 1:0] pos_reg;
    reg [16:0] timeout_cnt;
    reg [7:0] seg0, seg1, seg2, seg3;

    always @(posedge clk, negedge rst_n) begin
        if (!rst_n) begin
            state       <= WAIT_COM;
            pos_reg     <= 2'd0;
            timeout_cnt <= 17'd0;
            seg0        <= 8'hFF;
            seg1        <= 8'hFF;
            seg2        <= 8'hFF;
            seg3        <= 8'hFF;
        end else begin
            case (state)
                WAIT_COM: begin
                    timeout_cnt <= 17'd0;
                    if (new_data) begin
                        pos_reg <= fnd_data[1:0];
                        state   <= WAIT_CHAR;
                    end
                end

                WAIT_CHAR: begin
                    if (new_data) begin
                        case (pos_reg)
                            2'd0: seg0 <= fnd_data;
                            2'd1: seg1 <= fnd_data;
                            2'd2: seg2 <= fnd_data;
                            2'd3: seg3 <= fnd_data;
                        endcase
                        state <= WAIT_COM;
                    end else if (timeout_cnt == TIMEOUT - 1) begin
                        state <= WAIT_COM;
                    end else begin
                        timeout_cnt <= timeout_cnt + 1;
                    end
                end

                default: state <= WAIT_COM;
            endcase
        end
    end

    reg [SCAN_BIT+1:0] scan_cnt;

    always @(posedge clk, negedge rst_n) begin
        if (!rst_n) scan_cnt <= 0;
        else scan_cnt <= scan_cnt + 1;
    end

    wire [1:0] sel = scan_cnt[SCAN_BIT+1:SCAN_BIT];

    always @(*) begin
        case (sel)
            2'd0: begin
                fnd_com  = 4'b1110;
                fnd_char = seg0;
            end
            2'd1: begin
                fnd_com  = 4'b1101;
                fnd_char = seg1;
            end
            2'd2: begin
                fnd_com  = 4'b1011;
                fnd_char = seg2;
            end
            default: begin
                fnd_com  = 4'b0111;
                fnd_char = seg3;
            end
        endcase
    end

endmodule



