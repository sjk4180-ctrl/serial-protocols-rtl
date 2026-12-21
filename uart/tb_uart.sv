`timescale 1ns / 1ps

module tb_uart ();

    parameter CLK_FREQ = 100_000_000;
    parameter BAUD_RATE = 115200;

    logic clk;
    logic rst_n;
    // tx internal signal
    logic [7:0] tx_data;
    logic tx_start;
    logic tx_busy;
    logic tx_done;
    //tx external signal
    logic tx;
    // RX internal signal
    logic [7:0] rx_data;
    logic rx_done;
    // RXexternal port
    logic rx;
    logic loop;
    logic [7:0] uart_data;



    uart #(
        .CLK_FREQ (CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        // internal
        .tx_data(tx_data),
        .tx_start(tx_start),
        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .rx_data(rx_data),
        .rx_done(rx_done),
        // external port
        .tx(loop),
        .rx(loop)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // loopback으로 돌아온 수신 데이터 확인
    always @(posedge clk) if (rx_done) $display("[%t] RX Done! Data = %x", $time, rx_data);

    task UART_WriteData(logic [7:0] data);
        @(posedge clk);
        wait (tx_busy == 1'b0);
        tx_data  <= data;
        tx_start <= 1'b1;
        @(posedge clk);
        tx_start<=1'b0;
        wait(tx_done==1'b1);
        @(posedge clk)
        $display("[%t] TX Done! Data = %x", $time , tx_data);

    endtask




    initial begin
        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (2) @(posedge clk);

        uart_data = 8'b10101010;
        UART_WriteData(uart_data);
        uart_data = 8'b01010101;
        UART_WriteData(uart_data);
        uart_data = 8'b11001100;
        UART_WriteData(uart_data);
        uart_data = 8'b00110011;
        UART_WriteData(uart_data);


        repeat (2) @(posedge clk);
        $finish;

    end


endmodule
