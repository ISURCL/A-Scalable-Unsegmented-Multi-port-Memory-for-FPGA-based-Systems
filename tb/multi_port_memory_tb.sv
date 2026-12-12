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

module multi_port_memory_tb;
    parameter int PORTS          = 4;
    parameter int WIDTH          = 64;
    parameter int FRAGMENT_DEPTH = 512;
    parameter int REORDER_DEPTH  = 32;
    parameter int FIFO_DEPTH     = 32;

    localparam int DEPTH            = FRAGMENT_DEPTH * PORTS;
    localparam int ADDR_WIDTH       = $clog2(DEPTH);
    localparam int PORTS_ADDR_WIDTH = $clog2(PORTS);
    localparam int PART_BITS        = ADDR_WIDTH - PORTS_ADDR_WIDTH;

    logic                             rst;
    logic                             clk;
    logic [PORTS-1:0]                 rd_en;
    logic [PORTS-1:0]                 wr_en;
    logic [PORTS-1:0][WIDTH-1:0]      d;
    logic [PORTS-1:0][WIDTH-1:0]      q;
    logic [PORTS-1:0][ADDR_WIDTH-1:0] addr;
    logic [PORTS-1:0]                 stall;
    logic [PORTS-1:0]                 valid;
    logic [PORTS-1:0]                 full;

`ifdef USE_FULLY_CONNECTED
    localparam string ARCH_NAME = "fully_connected";
    fully_connected_multi_port_memory #(
        .PORTS(PORTS),
        .WIDTH(WIDTH),
        .FRAGMENT_DEPTH(FRAGMENT_DEPTH),
        .REORDER_DEPTH(REORDER_DEPTH),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) dut (
        .rst(rst),
        .clk(clk),
        .rd_en(rd_en),
        .wr_en(wr_en),
        .d(d),
        .q(q),
        .addr(addr),
        .stall(stall),
        .valid(valid),
        .full(full)
    );
`else
    localparam string ARCH_NAME = "omega";
    omega_multi_port_memory #(
        .PORTS(PORTS),
        .WIDTH(WIDTH),
        .FRAGMENT_DEPTH(FRAGMENT_DEPTH),
        .REORDER_DEPTH(REORDER_DEPTH),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) dut (
        .rst(rst),
        .clk(clk),
        .rd_en(rd_en),
        .wr_en(wr_en),
        .d(d),
        .q(q),
        .addr(addr),
        .stall(stall),
        .valid(valid),
        .full(full)
    );
`endif

    logic [PORTS-1:0][WIDTH-1:0] gold_q;
    logic [PORTS-1:0]            gold_valid;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [PORTS-1:0]            gold_full_unused;
    /* verilator lint_on UNUSEDSIGNAL */

    multi_port_memory_gold #(
        .PORTS(PORTS),
        .WIDTH(WIDTH),
        .FRAGMENT_DEPTH(FRAGMENT_DEPTH)
    ) gold_model (
        .rst(rst),
        .clk(clk),
        .rd_en(rd_en),
        .wr_en(wr_en),
        .d(d),
        .q(gold_q),
        .addr(addr),
        .stall('0),
        .valid(gold_valid),
        .full(gold_full_unused)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    logic [WIDTH-1:0] exp_fifo[PORTS][$];
    int   total_reads_checked;
    logic checking_enabled;

    function automatic logic [WIDTH-1:0] gen_rand_word();
        /* verilator lint_off UNUSEDSIGNAL */
        logic [63:0] r;
        /* verilator lint_on UNUSEDSIGNAL */
        r = {$urandom(), $urandom()};
        return r[WIDTH-1:0];
    endfunction

    task automatic clear_expected();
        for (int k = 0; k < PORTS; k++) begin
            exp_fifo[k].delete();
        end
    endtask

    task automatic wait_all_drained();
        logic pending;
        pending = 1'b1;
        while (pending) begin
            @(negedge clk);
            pending = 1'b0;
            for (int k = 0; k < PORTS; k++) begin
                if (exp_fifo[k].size() != 0) begin
                    pending = 1'b1;
                end
            end
        end
    endtask

    task automatic do_reset();
        checking_enabled = 1'b0;
        rst   = 1'b1;
        rd_en = '0;
        wr_en = '0;
        d     = '0;
        addr  = '0;
        stall = '0;
        repeat (4) @(negedge clk);
        if (full !== '1) begin
            $display("ERROR: expected all full bits asserted during reset, full=%b", full);
            $fatal(1);
        end
        clear_expected();
        rst = 1'b0;
        while (full !== '0) begin
            @(negedge clk);
            if (|valid) begin
                $display("ERROR: spurious valid=%b during reset initialization", valid);
                $fatal(1);
            end
        end
        checking_enabled = 1'b1;
    endtask

    always @(posedge clk) begin
        if (checking_enabled && !rst) begin
            for (int i = 0; i < PORTS; i++) begin
                if (gold_valid[i]) begin
                    exp_fifo[i].push_back(gold_q[i]);
                end
                if (valid[i]) begin
                    logic [WIDTH-1:0] exp_v;
                    if (exp_fifo[i].size() == 0) begin
                        $display("ERROR: %0t unexpected valid on port %0d got=%0h", $time, i, q[i]);
                        $fatal(1);
                    end
                    exp_v = exp_fifo[i].pop_front();
                    if (q[i] !== exp_v) begin
                        $display("ERROR: %0t port %0d data mismatch got=%0h exp=%0h",
                                 $time, i, q[i], exp_v);
                        $fatal(1);
                    end
                    total_reads_checked++;
                end
            end
        end
    end

    initial begin
        #10000000;
        $display("ERROR: multi_port_memory_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        total_reads_checked = 0;
        clear_expected();

        // 1. Reset & startup readiness
        do_reset();

        // 2. Single-port basic R/W and same-port RAW ordering
        wr_en[0] = 1'b1;
        addr[0]  = '0;
        d[0]     = WIDTH'(8'h42);
        @(negedge clk);
        wr_en[0] = 1'b0;
        rd_en[0] = 1'b1;
        @(negedge clk);
        rd_en[0] = 1'b0;
        wr_en[0] = 1'b1;
        d[0]     = WIDTH'(8'hA5);
        @(negedge clk);
        wr_en[0] = 1'b0;
        rd_en[0] = 1'b1;
        @(negedge clk);
        rd_en[0] = 1'b0;
        wait_all_drained();

        // 3. Multi-port parallel write initialization across entire memory space
        for (int cyc = 0; cyc < FRAGMENT_DEPTH; cyc++) begin
            while (|full) begin
                wr_en = '0;
                @(negedge clk);
            end
            for (int p = 0; p < PORTS; p++) begin
                wr_en[p] = 1'b1;
                addr[p]  = ADDR_WIDTH'(cyc * PORTS + p);
                d[p]     = gen_rand_word();
            end
            @(negedge clk);
        end
        wr_en = '0;
        repeat (DEPTH/PORTS + REORDER_DEPTH + 40) @(negedge clk);

        // 4. Multi-port concurrent random reads across full address space
        for (int cyc = 0; cyc < 1500; cyc++) begin
            for (int p = 0; p < PORTS; p++) begin
                if (!full[p]) begin
                    rd_en[p] = 1'b1;
                    addr[p]  = ADDR_WIDTH'($urandom_range(0, DEPTH - 1));
                end else begin
                    rd_en[p] = 1'b0;
                end
            end
            @(negedge clk);
        end
        rd_en = '0;
        wait_all_drained();

        // 5. Multi-port concurrent mixed R/W on disjoint per-port partitions
        for (int cyc = 0; cyc < 1000; cyc++) begin
            for (int p = 0; p < PORTS; p++) begin
                rd_en[p] = 1'b0;
                wr_en[p] = 1'b0;
                if (!full[p]) begin
                    logic [PART_BITS-1:0] off;
                    off     = PART_BITS'($urandom_range(0, (1 << PART_BITS) - 1));
                    addr[p] = {p[PORTS_ADDR_WIDTH-1:0], off};
                    if (($urandom() & 3) == 0) begin
                        wr_en[p] = 1'b1;
                        d[p]     = gen_rand_word();
                    end else begin
                        rd_en[p] = 1'b1;
                    end
                end
            end
            @(negedge clk);
        end
        rd_en = '0;
        wr_en = '0;
        wait_all_drained();

        // 6. Output stall backpressure test
        for (int cyc = 0; cyc < 500; cyc++) begin
            for (int p = 0; p < PORTS; p++) begin
                stall[p] = (($urandom() & 3) == 0);
                if (!full[p]) begin
                    rd_en[p] = 1'b1;
                    addr[p]  = ADDR_WIDTH'($urandom_range(0, DEPTH - 1));
                end else begin
                    rd_en[p] = 1'b0;
                end
            end
            @(negedge clk);
        end
        rd_en = '0;
        stall = '0;
        wait_all_drained();

        // 7. Mid-run reset recovery with in-flight traffic
        for (int p = 0; p < PORTS; p++) begin
            if (!full[p]) begin
                rd_en[p] = 1'b1;
                addr[p]  = ADDR_WIDTH'(p);
            end
        end
        @(negedge clk);
        do_reset();

        for (int p = 0; p < PORTS; p++) begin
            wr_en[p] = 1'b1;
            addr[p]  = ADDR_WIDTH'(p);
            d[p]     = WIDTH'(p + 8'h50);
        end
        @(negedge clk);
        wr_en = '0;
        for (int p = 0; p < PORTS; p++) begin
            rd_en[p] = 1'b1;
            addr[p]  = ADDR_WIDTH'(p);
        end
        @(negedge clk);
        rd_en = '0;
        wait_all_drained();

        $display("PASS: multi_port_memory_tb (%s, PORTS=%0d, WIDTH=%0d, FRAGMENT_DEPTH=%0d, REORDER_DEPTH=%0d, FIFO_DEPTH=%0d, checked=%0d reads)",
                 ARCH_NAME, PORTS, WIDTH, FRAGMENT_DEPTH, REORDER_DEPTH, FIFO_DEPTH, total_reads_checked);
        $finish;
    end

endmodule
