`timescale 1ns / 1ps

// I2C_Master_top 테스트벤치
// - 주소 0x50의 간단한 I2C Slave 모델(레지스터 256개)을 붙여 쓰기 / 읽기를 확인합니다.
// - 쓰기: START → [0x50|W] → [reg 0x10] → [0xA5] → [0x3C] → STOP
// - 읽기: START → [0x50|W] → [reg 0x10] → STOP → START → [0x50|R] → 데이터 2byte (ACK, NACK) → STOP

module tb_i2c_master ();

    logic clk, rst_n;
    logic cmd_start, cmd_write, cmd_read, cmd_stop;
    logic [7:0] tx_data, rx_data;
    logic ack_in, ack_out, busy, done;
    logic scl;
    tri1  sda;  // 풀업 저항

    int errors = 0;

    I2C_Master_top dut (.*);
    i2c_slave_model #(.ADDR(7'h50)) u_slave (.scl(scl), .sda(sda));

    initial clk = 0;
    always #5 clk = ~clk;  // 100MHz

    task automatic run_cmd(input logic s, w, r, p);
        @(posedge clk);
        cmd_start <= s;
        cmd_write <= w;
        cmd_read  <= r;
        cmd_stop  <= p;
        @(posedge clk);
        {cmd_start, cmd_write, cmd_read, cmd_stop} <= 4'b0;
        wait (done);
        @(posedge clk);
    endtask

    task automatic i2c_start();
        run_cmd(1, 0, 0, 0);
    endtask

    task automatic i2c_stop();
        run_cmd(0, 0, 0, 1);
    endtask

    task automatic i2c_write(input logic [7:0] data);
        tx_data = data;
        run_cmd(0, 1, 0, 0);
        if (ack_out !== 1'b0) begin
            $display("FAIL! NACK on write 0x%h", data);
            errors++;
        end else $display("WRITE 0x%h -> ACK", data);
    endtask

    task automatic i2c_read(input logic nack, output logic [7:0] data);
        ack_in = nack;
        run_cmd(0, 0, 1, 0);
        data = rx_data;
        $display("READ  0x%h (master sent %s)", data, nack ? "NACK" : "ACK");
    endtask

    logic [7:0] d0, d1;

    initial begin
        rst_n = 0;
        {cmd_start, cmd_write, cmd_read, cmd_stop} = 4'b0;
        tx_data = 0;
        ack_in  = 1;
        repeat (5) @(posedge clk);
        rst_n = 1;
        repeat (5) @(posedge clk);

        // 1) 쓰기
        i2c_start();
        i2c_write({7'h50, 1'b0});
        i2c_write(8'h10);
        i2c_write(8'hA5);
        i2c_write(8'h3C);
        i2c_stop();

        // 2) 읽기 (레지스터 포인터 설정 후 다시 START)
        i2c_start();
        i2c_write({7'h50, 1'b0});
        i2c_write(8'h10);
        i2c_stop();
        i2c_start();
        i2c_write({7'h50, 1'b1});
        i2c_read(1'b0, d0);  // ACK: 계속 읽기
        i2c_read(1'b1, d1);  // NACK: 마지막 바이트
        i2c_stop();

        if (d0 !== 8'hA5 || d1 !== 8'h3C) begin
            $display("FAIL! read 0x%h 0x%h (expected 0xa5 0x3c)", d0, d1);
            errors++;
        end

        // 3) 없는 주소로 쓰면 NACK
        i2c_start();
        tx_data = {7'h21, 1'b0};
        run_cmd(0, 1, 0, 0);
        if (ack_out === 1'b1) $display("WRITE 0x%h -> NACK (no device, expected)", tx_data);
        else begin
            $display("FAIL! expected NACK for address 0x21");
            errors++;
        end
        i2c_stop();

        if (errors == 0) $display("ALL PASS");
        else $display("%0d ERROR(S)", errors);
        $finish;
    end

endmodule


// 동작 확인용 I2C Slave 모델 (합성 대상 아님)
module i2c_slave_model #(
    parameter logic [6:0] ADDR = 7'h50
) (
    input logic scl,
    inout tri1  sda
);
    typedef enum {S_IDLE, S_ADDR, S_WRITE, S_READ} st_e;

    st_e        st = S_IDLE;
    logic [7:0] mem[0:255];
    logic [7:0] ptr = 0, shreg = 0, txreg = 0;
    int         bit_cnt = 0;
    logic       first_w = 0, sda_low = 0, in_ack = 0, master_ack = 0;

    assign sda = sda_low ? 1'b0 : 1'bz;

    // START / STOP: SCL이 HIGH일 때 SDA 변화
    always @(negedge sda) if (scl === 1'b1) begin
        st <= S_ADDR;
        bit_cnt <= 0;
        in_ack <= 0;
        sda_low <= 0;
    end
    always @(posedge sda) if (scl === 1'b1) begin
        st <= S_IDLE;
        sda_low <= 0;
    end

    // SCL 상승: 비트 샘플링
    always @(posedge scl) begin
        if (st == S_ADDR || st == S_WRITE) begin
            if (!in_ack && bit_cnt < 8) begin
                shreg   <= {shreg[6:0], sda};
                bit_cnt <= bit_cnt + 1;
            end
        end else if (st == S_READ && in_ack) begin
            master_ack <= (sda === 1'b0);
        end
    end

    // SCL 하강: SDA 구동
    always @(negedge scl) begin
        case (st)
            S_ADDR, S_WRITE: begin
                if (!in_ack && bit_cnt == 8) begin
                    in_ack <= 1;
                    if (st == S_ADDR) sda_low <= (shreg[7:1] == ADDR);
                    else sda_low <= 1;
                end else if (in_ack) begin
                    in_ack  <= 0;
                    bit_cnt <= 0;
                    sda_low <= 0;
                    if (st == S_ADDR) begin
                        if (shreg[7:1] != ADDR) st <= S_IDLE;
                        else if (shreg[0]) begin  // 읽기
                            st      <= S_READ;
                            txreg   <= {mem[ptr][6:0], 1'b0};
                            sda_low <= ~mem[ptr][7];
                            bit_cnt <= 1;
                        end else begin
                            st      <= S_WRITE;
                            first_w <= 1;
                        end
                    end else begin
                        if (first_w) begin
                            ptr     <= shreg;
                            first_w <= 0;
                        end else begin
                            mem[ptr] <= shreg;
                            ptr      <= ptr + 1;
                        end
                    end
                end
            end
            S_READ: begin
                if (!in_ack && bit_cnt < 8) begin
                    sda_low <= ~txreg[7];
                    txreg   <= {txreg[6:0], 1'b0};
                    bit_cnt <= bit_cnt + 1;
                end else if (!in_ack && bit_cnt == 8) begin
                    sda_low <= 0;  // 마스터 ACK를 위해 SDA 해제
                    in_ack  <= 1;
                    ptr     <= ptr + 1;
                end else if (in_ack) begin
                    in_ack <= 0;
                    if (master_ack) begin  // ACK면 다음 바이트
                        txreg   <= {mem[ptr][6:0], 1'b0};
                        sda_low <= ~mem[ptr][7];
                        bit_cnt <= 1;
                    end else st <= S_IDLE;  // NACK면 종료
                end
            end
            default: ;
        endcase
    end
endmodule
