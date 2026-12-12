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
    parameter PORTS          = 4;
    parameter WIDTH          = 64;
    parameter FRAGMENT_DEPTH = 512;
    parameter REORDER_DEPTH  = 32;
    parameter FIFO_DEPTH     = 32;

    localparam DEPTH            = FRAGMENT_DEPTH * PORTS;
    localparam ADDR_WIDTH       = $clog2(DEPTH);
    localparam PORTS_ADDR_WIDTH = $clog2(PORTS);
    localparam BANK_ADDR_WIDTH  = ADDR_WIDTH - PORTS_ADDR_WIDTH;
    localparam Q_CAP            = 65536;

    reg                        rst;
    reg                        clk;
    reg  [PORTS-1:0]           rd_en;
    reg  [PORTS-1:0]           wr_en;
    reg  [PORTS*WIDTH-1:0]     d;
    wire [PORTS*WIDTH-1:0]     q;
    reg  [PORTS*ADDR_WIDTH-1:0] addr;
    reg  [PORTS-1:0]           stall;
    wire [PORTS-1:0]           valid;
    wire [PORTS-1:0]           full;

`ifdef USE_FULLY_CONNECTED
    localparam [8*32-1:0] ARCH_NAME = "fully_connected";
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
    localparam [8*32-1:0] ARCH_NAME = "omega";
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

    wire [PORTS*WIDTH-1:0] gold_q;
    wire [PORTS-1:0]       gold_valid;
    wire [PORTS-1:0]       gold_full_unused;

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
        .stall({PORTS{1'b0}}),
        .valid(gold_valid),
        .full(gold_full_unused)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    reg [WIDTH-1:0] exp_fifo [0:PORTS-1][0:Q_CAP-1];
    integer exp_head [0:PORTS-1];
    integer exp_tail [0:PORTS-1];
    integer total_reads_checked;
    reg     checking_enabled;

    integer i, cyc, p;
    reg [WIDTH-1:0]      rand_w;
    reg [ADDR_WIDTH-1:0] tmp_addr;

    function [WIDTH-1:0] gen_rand_word;
        input integer seed_unused;
        reg [63:0] r;
        begin
            r = {$random, $random};
            gen_rand_word = r[WIDTH-1:0];
        end
    endfunction

    task clear_expected;
        integer k;
        begin
            for (k = 0; k < PORTS; k = k + 1) begin
                exp_head[k] = 0;
                exp_tail[k] = 0;
            end
        end
    endtask

    task wait_all_drained;
        integer k;
        reg pending;
        begin
            pending = 1'b1;
            while (pending) begin
                @(negedge clk);
                pending = 1'b0;
                for (k = 0; k < PORTS; k = k + 1) begin
                    if (exp_head[k] != exp_tail[k]) begin
                        pending = 1'b1;
                    end
                end
            end
        end
    endtask

    task do_reset;
        begin
            checking_enabled = 1'b0;
            rst   = 1'b1;
            rd_en = 0;
            wr_en = 0;
            d     = 0;
            addr  = 0;
            stall = 0;
            repeat (4) @(negedge clk);
            if (full !== {PORTS{1'b1}}) begin
                $display("ERROR: expected all full bits asserted during reset, full=%b", full);
                $fatal(1);
            end
            clear_expected();
            rst = 1'b0;
            while (full !== {PORTS{1'b0}}) begin
                @(negedge clk);
                if (|valid) begin
                    $display("ERROR: spurious valid=%b during reset initialization", valid);
                    $fatal(1);
                end
            end
            checking_enabled = 1'b1;
        end
    endtask

    // Monitor gold_valid and DUT valid
    always @(posedge clk) begin
        if (checking_enabled && !rst) begin
            for (i = 0; i < PORTS; i = i + 1) begin
                if (gold_valid[i]) begin
                    exp_fifo[i][exp_tail[i] & (Q_CAP - 1)] = gold_q[i*WIDTH +: WIDTH];
                    exp_tail[i] = exp_tail[i] + 1;
                end
                if (valid[i]) begin
                    if (exp_head[i] >= exp_tail[i]) begin
                        $display("ERROR: %0t unexpected valid on port %0d got=%0h", $time, i, q[i*WIDTH +: WIDTH]);
                        $fatal(1);
                    end
                    if (q[i*WIDTH +: WIDTH] !== exp_fifo[i][exp_head[i] & (Q_CAP - 1)]) begin
                        $display("ERROR: %0t port %0d data mismatch got=%0h exp=%0h (idx=%0d)",
                                 $time, i, q[i*WIDTH +: WIDTH], exp_fifo[i][exp_head[i] & (Q_CAP - 1)], exp_head[i]);
                        $fatal(1);
                    end
                    exp_head[i] = exp_head[i] + 1;
                    total_reads_checked = total_reads_checked + 1;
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
        addr[0 +: ADDR_WIDTH] = {ADDR_WIDTH{1'b0}};
        d[0 +: WIDTH] = {{(WIDTH > 8 ? WIDTH-8 : 0){1'b0}}, 8'h42};
        @(negedge clk);
        wr_en[0] = 1'b0;
        rd_en[0] = 1'b1;
        @(negedge clk);
        rd_en[0] = 1'b0;
        wr_en[0] = 1'b1;
        d[0 +: WIDTH] = {{(WIDTH > 8 ? WIDTH-8 : 0){1'b0}}, 8'hA5};
        @(negedge clk);
        wr_en[0] = 1'b0;
        rd_en[0] = 1'b1;
        @(negedge clk);
        rd_en[0] = 1'b0;
        wait_all_drained();

        // 3. Multi-port parallel write initialization across entire memory space
        for (cyc = 0; cyc < FRAGMENT_DEPTH; cyc = cyc + 1) begin
            while (|full) begin
                wr_en = 0;
                @(negedge clk);
            end
            for (p = 0; p < PORTS; p = p + 1) begin
                wr_en[p] = 1'b1;
                tmp_addr = cyc[ADDR_WIDTH-1:0] * PORTS[ADDR_WIDTH-1:0] + p[ADDR_WIDTH-1:0];
                addr[p*ADDR_WIDTH +: ADDR_WIDTH] = tmp_addr;
                rand_w = gen_rand_word(0);
                d[p*WIDTH +: WIDTH] = rand_w;
            end
            @(negedge clk);
        end
        wr_en = 0;
        // Allow posted writes to reach memory banks before cross-port reads
        repeat (DEPTH/PORTS + REORDER_DEPTH + 40) @(negedge clk);

        // 4. Multi-port concurrent random reads across full address space
        for (cyc = 0; cyc < 1500; cyc = cyc + 1) begin : rand_read_blk
            integer r_val;
            for (p = 0; p < PORTS; p = p + 1) begin
                if (!full[p]) begin
                    rd_en[p] = 1'b1;
                    r_val = $random & (DEPTH - 1);
                    tmp_addr = r_val[ADDR_WIDTH-1:0];
                    addr[p*ADDR_WIDTH +: ADDR_WIDTH] = tmp_addr;
                end else begin
                    rd_en[p] = 1'b0;
                end
            end
            @(negedge clk);
        end
        rd_en = 0;
        wait_all_drained();

        // 5. Multi-port concurrent mixed R/W on disjoint per-port partitions
        // Partition upper bits of bank-local address by port so every port hits all banks safely
        for (cyc = 0; cyc < 1000; cyc = cyc + 1) begin
            for (p = 0; p < PORTS; p = p + 1) begin
                rd_en[p] = 1'b0;
                wr_en[p] = 1'b0;
                if (!full[p]) begin : mix_rw_blk
                    integer rand_off;
                    rand_off = $random & ((1 << (ADDR_WIDTH - PORTS_ADDR_WIDTH)) - 1);
                    tmp_addr = (p[ADDR_WIDTH-1:0] << (ADDR_WIDTH - PORTS_ADDR_WIDTH)) | rand_off[ADDR_WIDTH-1:0];
                    addr[p*ADDR_WIDTH +: ADDR_WIDTH] = tmp_addr;
                    if (($random & 3) == 0) begin
                        wr_en[p] = 1'b1;
                        d[p*WIDTH +: WIDTH] = gen_rand_word(0);
                    end else begin
                        rd_en[p] = 1'b1;
                    end
                end
            end
            @(negedge clk);
        end
        rd_en = 0;
        wr_en = 0;
        wait_all_drained();

        // 6. Output stall backpressure test
        for (cyc = 0; cyc < 500; cyc = cyc + 1) begin : stall_blk
            integer r_val;
            for (p = 0; p < PORTS; p = p + 1) begin
                stall[p] = (($random & 3) == 0);
                if (!full[p]) begin
                    rd_en[p] = 1'b1;
                    r_val = $random & (DEPTH - 1);
                    tmp_addr = r_val[ADDR_WIDTH-1:0];
                    addr[p*ADDR_WIDTH +: ADDR_WIDTH] = tmp_addr;
                end else begin
                    rd_en[p] = 1'b0;
                end
            end
            @(negedge clk);
        end
        rd_en = 0;
        stall = 0;
        wait_all_drained();

        // 7. Mid-run reset recovery with in-flight traffic
        for (p = 0; p < PORTS; p = p + 1) begin
            if (!full[p]) begin
                rd_en[p] = 1'b1;
                addr[p*ADDR_WIDTH +: ADDR_WIDTH] = p[ADDR_WIDTH-1:0];
            end
        end
        @(negedge clk);
        do_reset();

        for (p = 0; p < PORTS; p = p + 1) begin
            wr_en[p] = 1'b1;
            addr[p*ADDR_WIDTH +: ADDR_WIDTH] = p[ADDR_WIDTH-1:0];
            d[p*WIDTH +: WIDTH] = {{(WIDTH > 8 ? WIDTH-8 : 0){1'b0}}, p[7:0] + 8'h50};
        end
        @(negedge clk);
        wr_en = 0;
        for (p = 0; p < PORTS; p = p + 1) begin
            rd_en[p] = 1'b1;
            addr[p*ADDR_WIDTH +: ADDR_WIDTH] = p[ADDR_WIDTH-1:0];
        end
        @(negedge clk);
        rd_en = 0;
        wait_all_drained();

        $display("PASS: multi_port_memory_tb (%0s, PORTS=%0d, WIDTH=%0d, FRAGMENT_DEPTH=%0d, REORDER_DEPTH=%0d, FIFO_DEPTH=%0d, checked=%0d reads)",
                 ARCH_NAME, PORTS, WIDTH, FRAGMENT_DEPTH, REORDER_DEPTH, FIFO_DEPTH, total_reads_checked);
        $finish;
    end

endmodule
