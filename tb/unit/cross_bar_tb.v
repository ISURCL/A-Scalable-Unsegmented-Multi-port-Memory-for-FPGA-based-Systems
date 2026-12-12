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
    localparam PORTS      = 4;
    localparam ADDR_BITS  = $clog2(PORTS);
    localparam PAYLOAD    = 16;
    localparam WIDTH      = PAYLOAD + ADDR_BITS;
    localparam FIFO_DEPTH = 16;

    reg                    rst;
    reg                    clk;
    reg  [PORTS-1:0]       wr_en;
    reg  [WIDTH*PORTS-1:0] d;
    wire [PORTS-1:0]       full;
    wire [PORTS-1:0]       valid;
    wire [WIDTH*PORTS-1:0] q;
    reg  [PORTS-1:0]       stall;
    wire [PORTS-1:0]       almost_full;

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

    reg [WIDTH-1:0] exp_q [0:PORTS-1][0:PORTS-1][0:63];
    integer exp_head [0:PORTS-1][0:PORTS-1];
    integer exp_tail [0:PORTS-1][0:PORTS-1];
    integer sent_cnt, recv_cnt;
    integer i, j, dst, src;

    always @(posedge clk) begin
        if (!rst) begin
            for (i = 0; i < PORTS; i = i + 1) begin
                if (valid[i]) begin
                    dst = {{(32-ADDR_BITS){1'b0}}, q[i*WIDTH +: ADDR_BITS]};
                    src = {24'd0, q[i*WIDTH + ADDR_BITS +: 8]};
                    if (dst != i) begin
                        $display("ERROR: misrouted packet arrived at port %0d with dst=%0d", i, dst);
                        $fatal(1);
                    end
                    if (exp_head[src][dst] >= exp_tail[src][dst]) begin
                        $display("ERROR: unexpected packet src=%0d dst=%0d", src, dst);
                        $fatal(1);
                    end
                    if (q[i*WIDTH +: WIDTH] !== exp_q[src][dst][exp_head[src][dst]]) begin
                        $display("ERROR: data mismatch src=%0d dst=%0d", src, dst);
                        $fatal(1);
                    end
                    exp_head[src][dst] = exp_head[src][dst] + 1;
                    recv_cnt = recv_cnt + 1;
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
        wr_en    = 0;
        d        = 0;
        stall    = 0;
        sent_cnt = 0;
        recv_cnt = 0;
        for (i = 0; i < PORTS; i = i + 1) begin
            for (j = 0; j < PORTS; j = j + 1) begin
                exp_head[i][j] = 0;
                exp_tail[i][j] = 0;
            end
        end

        repeat (4) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);

        // Send all-to-all permutations + congested traffic to port 0
        for (i = 0; i < 32; i = i + 1) begin
            for (j = 0; j < PORTS; j = j + 1) begin
                if (!almost_full[j]) begin
                    dst = (i < 16) ? ((i + j) % PORTS) : 0;
                    wr_en[j] = 1'b1;
                    d[j*WIDTH +: WIDTH] = {i[7:0], j[7:0], dst[ADDR_BITS-1:0]};
                    exp_q[j][dst][exp_tail[j][dst]] = d[j*WIDTH +: WIDTH];
                    exp_tail[j][dst] = exp_tail[j][dst] + 1;
                    sent_cnt = sent_cnt + 1;
                end else begin
                    wr_en[j] = 1'b0;
                end
            end
            @(negedge clk);
        end
        wr_en = 0;

        repeat (200) @(negedge clk);

        if (recv_cnt != sent_cnt) begin
            $display("ERROR: cross_bar count mismatch sent=%0d recv=%0d", sent_cnt, recv_cnt);
            $fatal(1);
        end

        $display("PASS: cross_bar_tb (%0d packets routed)", recv_cnt);
        $finish;
    end

endmodule
