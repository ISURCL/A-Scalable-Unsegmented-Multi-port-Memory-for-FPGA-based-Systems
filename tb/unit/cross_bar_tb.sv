/**
 * Copyright 2026 Kevin Townsend
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
`timescale 1ns/1ps

module cross_bar_tb;
    localparam int PORTS      = 4;
    localparam int ADDR_BITS  = $clog2(PORTS);
    localparam int PAYLOAD    = 16;
    localparam int WIDTH      = PAYLOAD + ADDR_BITS;
    localparam int FIFO_DEPTH = 16;

    logic                        rst;
    logic                        clk;
    logic [PORTS-1:0]            wr_en;
    logic [PORTS-1:0][WIDTH-1:0] d;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [PORTS-1:0]            full;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [PORTS-1:0]            valid;
    logic [PORTS-1:0][WIDTH-1:0] q;
    logic [PORTS-1:0]            stall;
    logic [PORTS-1:0]            almost_full;

    cross_bar #(
        .WIDTH(WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS),
        .FIFO_DEPTH(FIFO_DEPTH),
        .OUT_PORT_ADDR_LSB(0),
        .ALMOST_FULL_THRESHOLD(2)
    ) dut (
        .rst(rst),
        .clk(clk),
        .wr_en(wr_en),
        .d(d),
        .full(full),
        .valid(valid),
        .q(q),
        .stall(stall),
        .almost_full(almost_full)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    logic [WIDTH-1:0] exp_q[PORTS][PORTS][$];
    int sent_cnt, recv_cnt;

    always @(posedge clk) begin
        if (!rst) begin
            for (int i = 0; i < PORTS; i++) begin
                if (valid[i]) begin
                    int src;
                    logic [ADDR_BITS-1:0] dst;
                    logic [WIDTH-1:0] exp_v;
                    dst = q[i][0 +: ADDR_BITS];
                    src = int'(q[i][ADDR_BITS +: 8]);
                    if (int'(dst) != i) begin
                        $display("ERROR: misrouted packet arrived at port %0d with dst=%0d", i, dst);
                        $fatal(1);
                    end
                    if (exp_q[src][dst].size() == 0) begin
                        $display("ERROR: unexpected packet src=%0d dst=%0d", src, dst);
                        $fatal(1);
                    end
                    exp_v = exp_q[src][dst].pop_front();
                    if (q[i] !== exp_v) begin
                        $display("ERROR: data mismatch src=%0d dst=%0d", src, dst);
                        $fatal(1);
                    end
                    recv_cnt++;
                end
            end
        end
    end

    initial begin
        #100000;
        $display("ERROR: cross_bar_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst      = 1'b1;
        wr_en    = '0;
        d        = '0;
        stall    = '0;
        sent_cnt = 0;
        recv_cnt = 0;

        repeat (4) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);

        for (int i = 0; i < 32; i++) begin
            for (int j = 0; j < PORTS; j++) begin
                if (!almost_full[j]) begin
                    int dst;
                    dst      = (i < 16) ? ((i + j) % PORTS) : 0;
                    wr_en[j] = 1'b1;
                    d[j]     = {i[7:0], j[7:0], dst[ADDR_BITS-1:0]};
                    exp_q[j][dst].push_back(d[j]);
                    sent_cnt++;
                end else begin
                    wr_en[j] = 1'b0;
                end
            end
            @(negedge clk);
        end
        wr_en = '0;

        repeat (200) @(negedge clk);

        if (recv_cnt != sent_cnt) begin
            $display("ERROR: cross_bar count mismatch sent=%0d recv=%0d", sent_cnt, recv_cnt);
            $fatal(1);
        end

        $display("PASS: cross_bar_tb (%0d packets routed)", recv_cnt);
        $finish;
    end

endmodule
