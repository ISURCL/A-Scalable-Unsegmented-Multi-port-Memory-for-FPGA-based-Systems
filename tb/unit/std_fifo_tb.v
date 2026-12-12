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
    localparam WIDTH = 8;
    localparam DEPTH = 8;
    localparam DEPTH_ADDR_WIDTH = $clog2(DEPTH);

    reg                         rst;
    reg                         clk;
    reg                         push;
    reg                         pop;
    reg  [WIDTH-1:0]            d;
    wire [WIDTH-1:0]            q;
    wire                        full;
    wire                        empty;
    wire [DEPTH_ADDR_WIDTH:0]   count;
    wire                        almost_empty;
    wire                        almost_full;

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

    integer i;
    reg [WIDTH-1:0] expected [0:255];
    integer head, tail;

    initial begin
        #100000;
        $display("ERROR: std_fifo_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst  = 1'b1;
        push = 1'b0;
        pop  = 1'b0;
        d    = 0;
        head = 0;
        tail = 0;

        repeat (3) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);
        if (!empty || full || (count != 0)) begin
            $display("ERROR: initial empty/full/count mismatch");
            $fatal(1);
        end

        // Fill FIFO to capacity and check flags
        for (i = 0; i < DEPTH; i = i + 1) begin
            push = 1'b1;
            d    = i[WIDTH-1:0] + 8'h10;
            expected[tail] = d;
            tail = tail + 1;
            @(negedge clk);
        end
        push = 1'b0;
        if (!full || empty || (count != DEPTH)) begin
            $display("ERROR: expected full after %0d pushes, full=%b empty=%b count=%0d", DEPTH, full, empty, count);
            $fatal(1);
        end

        // Simultaneous push and pop while full: pop one, then stream push+pop
        pop = 1'b1;
        @(negedge clk);
        if (q !== expected[head]) begin
            $display("ERROR: pop mismatch got=%0h exp=%0h", q, expected[head]);
            $fatal(1);
        end
        head = head + 1;

        for (i = 0; i < 16; i = i + 1) begin
            push = 1'b1;
            pop  = 1'b1;
            d    = i[WIDTH-1:0] + 8'hA0;
            expected[tail] = d;
            tail = tail + 1;
            @(negedge clk);
            if (q !== expected[head]) begin
                $display("ERROR: simultaneous push/pop mismatch got=%0h exp=%0h", q, expected[head]);
                $fatal(1);
            end
            head = head + 1;
        end
        push = 1'b0;

        // Drain remainder
        while (!empty) begin
            pop = 1'b1;
            @(negedge clk);
            if (q !== expected[head]) begin
                $display("ERROR: drain mismatch got=%0h exp=%0h", q, expected[head]);
                $fatal(1);
            end
            head = head + 1;
        end
        pop = 1'b0;

        if ((head != tail) || !empty || (count != 0)) begin
            $display("ERROR: final drain check failed head=%0d tail=%0d", head, tail);
            $fatal(1);
        end

        $display("PASS: std_fifo_tb");
        $finish;
    end

endmodule
