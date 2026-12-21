`timescale 1ns / 1ps


module tb_spi_master ();

    logic       clk;
    logic       rst_n;
    logic [7:0] clk_div;
    logic       start;
    logic [7:0] tx_data;
    logic [7:0] rx_data;
    logic       busy;
    logic       done;
    logic       miso;
    logic       mosi;
    logic       sclk;
    logic       ss_n;

    logic       w_loop;

    initial clk = 0;
    always #5 clk = ~clk;

    // loopback(MOSI → MISO)으로 받은 데이터 확인
    always @(posedge clk) if (done) $display("[%t] SPI done: tx = %h, rx = %h", $time, tx_data, rx_data);


    spi_master dut (
        .*,
        .miso(w_loop),
        .mosi(w_loop)
    );


    task spi_send_data(logic [7:0] data);
        tx_data = data;
        start   = 1'b1;
        @(posedge clk);
        start = 1'b0;
        wait (done);
        @(posedge clk);
    endtask

    initial begin
        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (3) @(posedge clk);

        clk_div = 4;  //SCLK = 10Mbps
        @(posedge clk);
        spi_send_data(8'haa);

        repeat (10) @(posedge clk);
        $finish;
        //wait();

    end



endmodule
