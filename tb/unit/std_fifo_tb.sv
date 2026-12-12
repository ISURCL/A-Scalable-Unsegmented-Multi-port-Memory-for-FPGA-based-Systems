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

module std_fifo_tb;
    localparam int WIDTH            = 8;
    localparam int DEPTH            = 8;
    localparam int DEPTH_ADDR_WIDTH = $clog2(DEPTH);

    logic                        rst;
    logic                        clk;
    logic                        push;
    logic                        pop;
    logic [WIDTH-1:0]            d;
    logic [WIDTH-1:0]            q;
    logic                        full;
    logic                        empty;
    logic [DEPTH_ADDR_WIDTH:0]   count;
    logic                        almost_empty;
    logic                        almost_full;

    std_fifo #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .ALMOST_EMPTY_COUNT(1),
        .ALMOST_FULL_COUNT(1)
    ) dut (
        .rst(rst),
        .clk(clk),
        .push(push),
        .pop(pop),
        .d(d),
        .q(q),
        .full(full),
        .empty(empty),
        .count(count),
        .almost_empty(almost_empty),
        .almost_full(almost_full)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    logic [WIDTH-1:0] expected[$];

    initial begin
        #100000;
        $display("ERROR: std_fifo_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst  = 1'b1;
        push = 1'b0;
        pop  = 1'b0;
        d    = '0;

        repeat (3) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);
        if (!empty || full || (count != 0) || !almost_empty || almost_full) begin
            $display("ERROR: initial empty/full/count mismatch");
            $fatal(1);
        end

        // Fill FIFO to capacity
        for (int i = 0; i < DEPTH; i++) begin
            push = 1'b1;
            d    = i[WIDTH-1:0] + 8'h10;
            expected.push_back(d);
            @(negedge clk);
        end
        push = 1'b0;
        if (!full || empty || (count != DEPTH[DEPTH_ADDR_WIDTH:0]) || almost_empty || !almost_full) begin
            $display("ERROR: expected full after %0d pushes, full=%b empty=%b count=%0d", DEPTH, full, empty, count);
            $fatal(1);
        end

        // Pop one, then stream simultaneous push+pop
        pop = 1'b1;
        @(negedge clk);
        begin
            logic [WIDTH-1:0] exp_v;
            exp_v = expected.pop_front();
            if (q !== exp_v) begin
                $display("ERROR: pop mismatch got=%0h exp=%0h", q, exp_v);
                $fatal(1);
            end
        end

        for (int i = 0; i < 16; i++) begin
            logic [WIDTH-1:0] exp_v;
            push = 1'b1;
            pop  = 1'b1;
            d    = i[WIDTH-1:0] + 8'hA0;
            expected.push_back(d);
            @(negedge clk);
            exp_v = expected.pop_front();
            if (q !== exp_v) begin
                $display("ERROR: simultaneous push/pop mismatch got=%0h exp=%0h", q, exp_v);
                $fatal(1);
            end
        end
        push = 1'b0;

        // Drain remainder
        while (!empty) begin
            logic [WIDTH-1:0] exp_v;
            pop = 1'b1;
            @(negedge clk);
            exp_v = expected.pop_front();
            if (q !== exp_v) begin
                $display("ERROR: drain mismatch got=%0h exp=%0h", q, exp_v);
                $fatal(1);
            end
        end
        pop = 1'b0;

        if ((expected.size() != 0) || !empty || (count != 0)) begin
            $display("ERROR: final drain check failed remaining=%0d", expected.size());
            $fatal(1);
        end

        $display("PASS: std_fifo_tb");
        $finish;
    end

endmodule
