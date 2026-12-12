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

module arbiter_tb;
    localparam int WIDTH      = 16;
    localparam int PORTS      = 4;
    localparam int FIFO_DEPTH = 16;

    logic                         rst;
    logic                         clk;
    logic [PORTS-1:0]             push;
    logic [PORTS-1:0][WIDTH-1:0]  d;
    logic [PORTS-1:0]             full;
    logic [WIDTH-1:0]             q;
    logic                         stall;
    logic                         valid;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [PORTS-1:0]             almost_full;
    /* verilator lint_on UNUSEDSIGNAL */

    arbiter #(
        .WIDTH(WIDTH),
        .PORTS(PORTS),
        .FIFO_DEPTH(FIFO_DEPTH),
        .ALMOST_FULL_THRESHOLD(1)
    ) dut (
        .rst(rst),
        .clk(clk),
        .push(push),
        .d(d),
        .full(full),
        .q(q),
        .stall(stall),
        .valid(valid),
        .almost_full(almost_full)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    logic [WIDTH-1:0] expected_lane[PORTS][$];
    int total_pushed;
    int total_received;

    always @(posedge clk) begin
        if (!rst && valid) begin
            int lane_id;
            logic [WIDTH-1:0] exp_v;
            lane_id = int'(q[15:8]);
            if ((lane_id < 0) || (lane_id >= PORTS)) begin
                $display("ERROR: invalid lane_id %0d in output %0h", lane_id, q);
                $fatal(1);
            end
            if (expected_lane[lane_id].size() == 0) begin
                $display("ERROR: unexpected output on lane %0d value %0h", lane_id, q);
                $fatal(1);
            end
            exp_v = expected_lane[lane_id].pop_front();
            if (q !== exp_v) begin
                $display("ERROR: lane %0d mismatch got=%0h exp=%0h", lane_id, q, exp_v);
                $fatal(1);
            end
            total_received++;
        end
    end

    initial begin
        #100000;
        $display("ERROR: arbiter_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst            = 1'b1;
        push           = '0;
        d              = '0;
        stall          = 1'b0;
        total_pushed   = 0;
        total_received = 0;

        repeat (4) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);

        for (int i = 0; i < 8; i++) begin
            for (int lane_id = 0; lane_id < PORTS; lane_id++) begin
                if (!full[lane_id]) begin
                    push[lane_id] = 1'b1;
                    d[lane_id]    = {lane_id[7:0], i[7:0]};
                    expected_lane[lane_id].push_back(d[lane_id]);
                    total_pushed++;
                end else begin
                    push[lane_id] = 1'b0;
                end
            end
            @(negedge clk);
        end
        push = '0;

        repeat (5) @(negedge clk);
        stall = 1'b1;
        repeat (6) @(negedge clk);
        stall = 1'b0;

        repeat (100) @(negedge clk);

        if (total_received != total_pushed) begin
            $display("ERROR: arbiter dropped items pushed=%0d received=%0d", total_pushed, total_received);
            $fatal(1);
        end

        $display("PASS: arbiter_tb (%0d items arbitrated)", total_received);
        $finish;
    end

endmodule
