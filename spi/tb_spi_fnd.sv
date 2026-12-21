`timescale 1ns / 1ps

// spi_master -> spi_fnd_controller 통합 테스트벤치
// [자리 번호 1byte] + [세그먼트 값 1byte] 순서로 보내고 해당 자리의 레지스터 값을 확인합니다.

module tb_spi_fnd ();

    logic clk, rst_n;
    logic [7:0] clk_div, tx_data, rx_data;
    logic start, busy, done;
    logic miso, mosi, sclk, ss_n;
    logic [3:0] fnd_com;
    logic [7:0] fnd_char;
    int errors = 0;

    spi_master U_MASTER (.*);
    spi_fnd_controller #() U_FND_TOP (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .mosi(mosi), .ss_n(ss_n), .miso(miso),
        .fnd_com(fnd_com), .fnd_char(fnd_char)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    task spi_send(input logic [7:0] data);
        @(posedge clk);
        tx_data <= data;
        start   <= 1'b1;
        @(posedge clk);
        start <= 1'b0;
        wait (done);
        repeat (10) @(posedge clk);  // change 신호가 clk 영역으로 넘어올 시간
    endtask

    task fnd_write(input logic [1:0] pos, input logic [7:0] seg);
        logic [7:0] got;
        spi_send({6'd0, pos});
        spi_send(seg);
        case (pos)
            2'd0: got = U_FND_TOP.U_FND.seg0;
            2'd1: got = U_FND_TOP.U_FND.seg1;
            2'd2: got = U_FND_TOP.U_FND.seg2;
            2'd3: got = U_FND_TOP.U_FND.seg3;
        endcase
        if (got == seg) $display("PASS! digit %0d = 0x%h", pos, got);
        else begin
            $display("FAIL! digit %0d = 0x%h (expected 0x%h)", pos, got, seg);
            errors++;
        end
    endtask

    initial begin
        rst_n = 0; start = 0; tx_data = 0;
        clk_div = 4;  // SCLK = 10MHz
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (3) @(posedge clk);

        fnd_write(2'd0, 8'hC0);  // '0'
        fnd_write(2'd1, 8'hF9);  // '1'
        fnd_write(2'd2, 8'hA4);  // '2'
        fnd_write(2'd3, 8'hB0);  // '3'

        if (errors == 0) $display("ALL PASS");
        $finish;
    end

endmodule
