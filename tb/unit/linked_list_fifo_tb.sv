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

module linked_list_fifo_tb;
    localparam int WIDTH      = 16;
    localparam int DEPTH      = 32;
    localparam int FIFOS      = 8;
    localparam int LOG2_FIFOS = $clog2(FIFOS);
    localparam int LOG2_DEPTH = $clog2(DEPTH);

    logic                             rst;
    logic                             clk;
    logic                             push;
    logic [LOG2_FIFOS-1:0]            push_fifo;
    logic                             pop;
    logic [LOG2_FIFOS-1:0]            pop_fifo;
    logic [WIDTH-1:0]                 d;
    logic [WIDTH-1:0]                 q;
    logic                             empty;
    logic                             full;
    logic [FIFOS-1:0][LOG2_DEPTH-1:0] count;
    logic                             almost_full;
    logic [LOG2_DEPTH:0]              free_count;
    logic [LOG2_FIFOS-1:0]            empty_check_fifo;
    logic                             empty_check2;

    linked_list_fifo #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .FIFOS(FIFOS),
        .GEN_COUNTERS(1),
        .GEN_EMPTY_CHECK(1),
        .GEN_OVERFLOW_PROTECTION(1),
        .GEN_UNDERFLOW_PROTECTION(1)
    ) dut (
        .rst(rst),
        .clk(clk),
        .push(push),
        .push_fifo(push_fifo),
        .pop(pop),
        .pop_fifo(pop_fifo),
        .d(d),
        .q(q),
        .empty(empty),
        .full(full),
        .count(count),
        .almost_full(almost_full),
        .free_count(free_count),
        .empty_check_fifo(empty_check_fifo),
        .empty_check2(empty_check2)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    logic [WIDTH-1:0] ref_q[FIFOS][$];
    int total_ops;

    initial begin
        #500000;
        $display("ERROR: linked_list_fifo_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst              = 1'b1;
        push             = 1'b0;
        push_fifo        = '0;
        pop              = 1'b0;
        pop_fifo         = '0;
        d                = '0;
        empty_check_fifo = '0;
        total_ops        = 0;

        repeat (4) @(negedge clk);
        if (!full || !almost_full || !empty) begin
            $display("ERROR: linked_list_fifo flags should block during reset");
            $fatal(1);
        end
        rst = 1'b0;
        while (full) @(negedge clk);

        if (int'(free_count) != (DEPTH - FIFOS)) begin
            $display("ERROR: expected free_count=%0d got=%0d", DEPTH - FIFOS, free_count);
            $fatal(1);
        end

        // Fill across colors to capacity (DEPTH - FIFOS)
        for (int i = 0; i < DEPTH - FIFOS; i++) begin
            logic [LOG2_FIFOS-1:0] c;
            c         = LOG2_FIFOS'(i % FIFOS);
            push      = 1'b1;
            push_fifo = c;
            d         = i[WIDTH-1:0] + 16'h0100;
            ref_q[c].push_back(d);
            @(negedge clk);
        end
        push = 1'b0;
        if (!full || (free_count != 0)) begin
            $display("ERROR: expected full after filling DEPTH-FIFOS=%0d items", DEPTH - FIFOS);
            $fatal(1);
        end

        // Drain all colors and check data + empty_check2 + count[c]
        for (int c = 0; c < FIFOS; c++) begin
            empty_check_fifo = c[LOG2_FIFOS-1:0];
            pop_fifo         = c[LOG2_FIFOS-1:0];
            #1;
            if (int'(count[c]) != ref_q[c].size()) begin
                $display("ERROR: count[%0d]=%0d expected=%0d", c, count[c], ref_q[c].size());
                $fatal(1);
            end
            while (!empty) begin
                logic [WIDTH-1:0] exp_val;
                if (empty_check2) begin
                    $display("ERROR: empty_check2 disagrees with empty for color %0d", c);
                    $fatal(1);
                end
                pop     = 1'b1;
                exp_val = ref_q[c].pop_front();
                @(negedge clk);
                if (q !== exp_val) begin
                    $display("ERROR: color %0d drain mismatch got=%0h exp=%0h", c, q, exp_val);
                    $fatal(1);
                end
                total_ops++;
            end
            pop = 1'b0;
            #1;
            if (!empty_check2) begin
                $display("ERROR: empty_check2 not asserted when color %0d drained", c);
                $fatal(1);
            end
        end

        // Randomized concurrent push/pop including same-color push+pop with 1 item
        for (int step = 0; step < 500; step++) begin
            logic [LOG2_FIFOS-1:0] p_c, g_c;
            logic do_push, do_pop;
            logic [WIDTH-1:0] exp_val;
            p_c       = LOG2_FIFOS'($urandom_range(0, FIFOS - 1));
            g_c       = LOG2_FIFOS'($urandom_range(0, FIFOS - 1));
            push_fifo = p_c;
            pop_fifo  = g_c;
            #1;
            do_push = !full && (($urandom() & 1) != 0);
            do_pop  = !empty && (($urandom() & 1) != 0);
            push    = do_push;
            pop     = do_pop;
            d       = step[WIDTH-1:0] + 16'h5000;
            if (do_push) begin
                ref_q[p_c].push_back(d);
            end
            if (do_pop) begin
                exp_val = ref_q[g_c].pop_front();
            end
            @(negedge clk);
            if (do_pop) begin
                if (q !== exp_val) begin
                    $display("ERROR: random step=%0d color=%0d mismatch got=%0h exp=%0h", step, g_c, q, exp_val);
                    $fatal(1);
                end
                total_ops++;
            end
        end
        push = 1'b0;
        pop  = 1'b0;

        // Mid-run reset check
        rst = 1'b1;
        repeat (3) @(negedge clk);
        rst = 1'b0;
        while (full) @(negedge clk);
        if (int'(free_count) != (DEPTH - FIFOS)) begin
            $display("ERROR: post-reset free_count=%0d expected=%0d", free_count, DEPTH - FIFOS);
            $fatal(1);
        end

        $display("PASS: linked_list_fifo_tb (%0d pops verified)", total_ops);
        $finish;
    end

endmodule
