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
    parameter PORTS          = 4;
    parameter WIDTH          = 64;
    parameter FRAGMENT_DEPTH = 512;
    parameter REORDER_DEPTH  = 64;
    parameter FIFO_DEPTH     = 64;
    parameter BENCH_CYCLES   = 10000;
    parameter OUT_CSV        = "";

    localparam DEPTH      = FRAGMENT_DEPTH * PORTS;
    localparam ADDR_WIDTH = $clog2(DEPTH);
    localparam Q_CAP      = 65536;

    reg                         rst;
    reg                         clk;
    reg  [PORTS-1:0]            rd_en;
    reg  [PORTS-1:0]            wr_en;
    reg  [PORTS*WIDTH-1:0]      d;
    wire [PORTS*WIDTH-1:0]      q;
    reg  [PORTS*ADDR_WIDTH-1:0] addr;
    wire [PORTS-1:0]            valid;
    wire [PORTS-1:0]            full;

`ifdef USE_FULLY_CONNECTED
    localparam [8*20-1:0] ARCH_NAME = "fully_connected";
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
        .stall({PORTS{1'b0}}),
        .valid(valid),
        .full(full)
    );
`else
    localparam [8*20-1:0] ARCH_NAME = "omega";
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
        .stall({PORTS{1'b0}}),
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
    reg     checking_enabled;
    integer i, p, cyc;

    always @(posedge clk) begin
        if (checking_enabled && !rst) begin
            for (i = 0; i < PORTS; i = i + 1) begin
                if (gold_valid[i]) begin
                    exp_fifo[i][exp_tail[i] & (Q_CAP - 1)] = gold_q[i*WIDTH +: WIDTH];
                    exp_tail[i] = exp_tail[i] + 1;
                end
                if (valid[i]) begin
                    if (exp_head[i] >= exp_tail[i]) begin
                        $display("ERROR: unexpected valid on port %0d", i);
                        $fatal(1);
                    end
                    if (q[i*WIDTH +: WIDTH] !== exp_fifo[i][exp_head[i] & (Q_CAP - 1)]) begin
                        $display("ERROR: data mismatch on port %0d got=%0h exp=%0h",
                                 i, q[i*WIDTH +: WIDTH], exp_fifo[i][exp_head[i] & (Q_CAP - 1)]);
                        $fatal(1);
                    end
                    exp_head[i] = exp_head[i] + 1;
                end
            end
        end
    end

    integer sent_cnt [0:PORTS-1];
    integer total_sent;
    integer drain_cycles;
    integer seq_lat, rand_lat, cong_lat, seg_lat;
    real    seq_tp,  rand_tp,  cong_tp,  seg_tp;

    task run_workload;
        input integer mode; // 0=seq, 1=rand, 2=congested, 3=segregated
        output real    out_tp;
        output integer out_lat;
        reg [ADDR_WIDTH-1:0] next_addr [0:PORTS-1];
        reg pending;
        integer r_addr;
        begin
            total_sent = 0;
            for (p = 0; p < PORTS; p = p + 1) begin
                sent_cnt[p] = 0;
                r_addr      = $random & (DEPTH - 1);
                next_addr[p] = (mode == 3) ? p[ADDR_WIDTH-1:0] :
                               (mode == 1) ? r_addr[ADDR_WIDTH-1:0] :
                                             {ADDR_WIDTH{1'b0}};
            end

            for (cyc = 0; cyc < BENCH_CYCLES; cyc = cyc + 1) begin
                for (p = 0; p < PORTS; p = p + 1) begin
                    if (!full[p]) begin
                        rd_en[p] = 1'b1;
                        addr[p*ADDR_WIDTH +: ADDR_WIDTH] = next_addr[p];
                        sent_cnt[p] = sent_cnt[p] + 1;
                        if (mode == 0) begin
                            next_addr[p] = next_addr[p] + 1'b1;
                        end else if (mode == 1) begin
                            r_addr = $random & (DEPTH - 1);
                            next_addr[p] = r_addr[ADDR_WIDTH-1:0];
                        end
                    end else begin
                        rd_en[p] = 1'b0;
                    end
                end
                @(negedge clk);
            end
            rd_en = 0;

            drain_cycles = 0;
            pending = 1'b1;
            while (pending) begin
                @(negedge clk);
                drain_cycles = drain_cycles + 1;
                pending = 1'b0;
                for (p = 0; p < PORTS; p = p + 1) begin
                    if (exp_head[p] != exp_tail[p]) begin
                        pending = 1'b1;
                    end
                end
            end

            for (p = 0; p < PORTS; p = p + 1) begin
                total_sent = total_sent + sent_cnt[p];
            end
            out_tp  = (100.0 * total_sent) / (PORTS * BENCH_CYCLES);
            out_lat = drain_cycles;
        end
    endtask

    integer fd;
    integer a_idx;

    initial begin
        #100000000;
        $display("ERROR: multi_port_memory_bench watchdog timeout");
        $fatal(1);
    end

    initial begin
        checking_enabled = 1'b0;
        rst   = 1'b1;
        rd_en = 0;
        wr_en = 0;
        d     = 0;
        addr  = 0;
        for (p = 0; p < PORTS; p = p + 1) begin
            exp_head[p] = 0;
            exp_tail[p] = 0;
        end

        repeat (4) @(negedge clk);
        rst = 1'b0;
        while (full !== {PORTS{1'b0}}) @(negedge clk);
        checking_enabled = 1'b1;

        // Preload entire memory with deterministic values
        for (a_idx = 0; a_idx < DEPTH; a_idx = a_idx + 1) begin
            while (full[0]) begin
                wr_en[0] = 1'b0;
                @(negedge clk);
            end
            wr_en[0] = 1'b1;
            addr[0 +: ADDR_WIDTH] = a_idx[ADDR_WIDTH-1:0];
            d[0 +: WIDTH] = {{(WIDTH > 32 ? WIDTH-32 : 0){1'b0}}, a_idx[31:0] ^ 32'hA5A5_5A5A};
            @(negedge clk);
        end
        wr_en = 0;
        repeat (DEPTH/PORTS + REORDER_DEPTH + 40) @(negedge clk);

        run_workload(0, seq_tp,  seq_lat);
        run_workload(1, rand_tp, rand_lat);
        run_workload(2, cong_tp, cong_lat);
        run_workload(3, seg_tp,  seg_lat);

        $display("");
        $display("=== Benchmark Summary (%0s) ===", ARCH_NAME);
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
            $fwrite(fd, "%0s,%0d,%0d,%0d,%0d,%0d,%0d,%.2f,%0d,%.2f,%0d,%.2f,%0d,%.2f,%0d\n",
                    ARCH_NAME, PORTS, WIDTH, FRAGMENT_DEPTH, REORDER_DEPTH, FIFO_DEPTH, BENCH_CYCLES,
                    seq_tp, seq_lat, rand_tp, rand_lat, cong_tp, cong_lat, seg_tp, seg_lat);
            $fclose(fd);
        end

        $display("PASS: multi_port_memory_bench (%0s)", ARCH_NAME);
        $finish;
    end

endmodule
