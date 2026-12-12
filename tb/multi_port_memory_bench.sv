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

module multi_port_memory_bench;
    parameter int    PORTS          = 4;
    parameter int    WIDTH          = 64;
    parameter int    FRAGMENT_DEPTH = 512;
    parameter int    REORDER_DEPTH  = 64;
    parameter int    FIFO_DEPTH     = 64;
    parameter int    BENCH_CYCLES   = 10000;
    parameter string OUT_CSV        = "";

    localparam int DEPTH      = FRAGMENT_DEPTH * PORTS;
    localparam int ADDR_WIDTH = $clog2(DEPTH);

    logic                             rst;
    logic                             clk;
    logic [PORTS-1:0]                 rd_en;
    logic [PORTS-1:0]                 wr_en;
    logic [PORTS-1:0][WIDTH-1:0]      d;
    logic [PORTS-1:0][WIDTH-1:0]      q;
    logic [PORTS-1:0][ADDR_WIDTH-1:0] addr;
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
        .stall('0),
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
        .stall('0),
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
    logic checking_enabled;

    always @(posedge clk) begin
        if (checking_enabled && !rst) begin
            for (int i = 0; i < PORTS; i++) begin
                if (gold_valid[i]) begin
                    exp_fifo[i].push_back(gold_q[i]);
                end
                if (valid[i]) begin
                    logic [WIDTH-1:0] exp_v;
                    if (exp_fifo[i].size() == 0) begin
                        $display("ERROR: unexpected valid on port %0d", i);
                        $fatal(1);
                    end
                    exp_v = exp_fifo[i].pop_front();
                    if (q[i] !== exp_v) begin
                        $display("ERROR: data mismatch on port %0d got=%0h exp=%0h", i, q[i], exp_v);
                        $fatal(1);
                    end
                end
            end
        end
    end

    task automatic run_workload(
        input  int  mode, // 0=seq, 1=rand, 2=congested, 3=segregated
        output real out_tp,
        output int  out_lat
    );
        logic [ADDR_WIDTH-1:0] next_addr [0:PORTS-1];
        int sent_cnt [0:PORTS-1];
        int total_sent;
        int drain_cycles;
        logic pending;

        total_sent = 0;
        for (int p = 0; p < PORTS; p++) begin
            sent_cnt[p]  = 0;
            next_addr[p] = (mode == 3) ? ADDR_WIDTH'(p) :
                           (mode == 1) ? ADDR_WIDTH'($urandom_range(0, DEPTH - 1)) :
                                         '0;
        end

        for (int cyc = 0; cyc < BENCH_CYCLES; cyc++) begin
            for (int p = 0; p < PORTS; p++) begin
                if (!full[p]) begin
                    rd_en[p]    = 1'b1;
                    addr[p]     = next_addr[p];
                    sent_cnt[p]++;
                    if (mode == 0) begin
                        next_addr[p] = next_addr[p] + 1'b1;
                    end else if (mode == 1) begin
                        next_addr[p] = ADDR_WIDTH'($urandom_range(0, DEPTH - 1));
                    end
                end else begin
                    rd_en[p] = 1'b0;
                end
            end
            @(negedge clk);
        end
        rd_en = '0;

        drain_cycles = 0;
        pending = 1'b1;
        while (pending) begin
            @(negedge clk);
            drain_cycles++;
            pending = 1'b0;
            for (int p = 0; p < PORTS; p++) begin
                if (exp_fifo[p].size() != 0) begin
                    pending = 1'b1;
                end
            end
        end

        for (int p = 0; p < PORTS; p++) begin
            total_sent += sent_cnt[p];
        end
        out_tp  = (100.0 * total_sent) / (PORTS * BENCH_CYCLES);
        out_lat = drain_cycles;
    endtask

    int  seq_lat, rand_lat, cong_lat, seg_lat;
    real seq_tp,  rand_tp,  cong_tp,  seg_tp;
    int  fd;

    initial begin
        #100000000;
        $display("ERROR: multi_port_memory_bench watchdog timeout");
        $fatal(1);
    end

    initial begin
        checking_enabled = 1'b0;
        rst   = 1'b1;
        rd_en = '0;
        wr_en = '0;
        d     = '0;
        addr  = '0;

        repeat (4) @(negedge clk);
        rst = 1'b0;
        while (full !== '0) @(negedge clk);
        checking_enabled = 1'b1;

        for (int a_idx = 0; a_idx < DEPTH; a_idx++) begin
            while (full[0]) begin
                wr_en[0] = 1'b0;
                @(negedge clk);
            end
            wr_en[0] = 1'b1;
            addr[0]  = ADDR_WIDTH'(a_idx);
            d[0]     = WIDTH'(a_idx ^ 32'hA5A5_5A5A);
            @(negedge clk);
        end
        wr_en = '0;
        repeat (DEPTH/PORTS + REORDER_DEPTH + 40) @(negedge clk);

        run_workload(0, seq_tp,  seq_lat);
        run_workload(1, rand_tp, rand_lat);
        run_workload(2, cong_tp, cong_lat);
        run_workload(3, seg_tp,  seg_lat);

        $display("");
        $display("=== Benchmark Summary (%s) ===", ARCH_NAME);
        $display("PORTS=%0d  WIDTH=%0d  FRAGMENT_DEPTH=%0d  REORDER_DEPTH=%0d  FIFO_DEPTH=%0d  CYCLES=%0d",
                 PORTS, WIDTH, FRAGMENT_DEPTH, REORDER_DEPTH, FIFO_DEPTH, BENCH_CYCLES);
        $display("---------------------------------------------------------------");
        $display("Workload      | Throughput (%%) | Drain Latency (cycles)");
        $display("---------------------------------------------------------------");
        $display("Sequential    | %13.2f | %0d", seq_tp,  seq_lat);
        $display("Random        | %13.2f | %0d", rand_tp, rand_lat);
        $display("Congested     | %13.2f | %0d", cong_tp, cong_lat);
        $display("Segregated    | %13.2f | %0d", seg_tp,  seg_lat);
        $display("---------------------------------------------------------------");

        if (OUT_CSV != "") begin
            fd = $fopen(OUT_CSV, "w");
            $fwrite(fd, "arch,ports,width,fragment_depth,reorder_depth,fifo_depth,cycles,seq_tp_pct,seq_lat,rand_tp_pct,rand_lat,cong_tp_pct,cong_lat,seg_tp_pct,seg_lat\n");
            $fwrite(fd, "%s,%0d,%0d,%0d,%0d,%0d,%0d,%.2f,%0d,%.2f,%0d,%.2f,%0d,%.2f,%0d\n",
                    ARCH_NAME, PORTS, WIDTH, FRAGMENT_DEPTH, REORDER_DEPTH, FIFO_DEPTH, BENCH_CYCLES,
                    seq_tp, seq_lat, rand_tp, rand_lat, cong_tp, cong_lat, seg_tp, seg_lat);
            $fclose(fd);
        end

        $display("PASS: multi_port_memory_bench (%s)", ARCH_NAME);
        $finish;
    end

endmodule
