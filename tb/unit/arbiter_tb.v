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
    localparam WIDTH      = 16;
    localparam PORTS      = 4;
    localparam FIFO_DEPTH = 16;

    reg                    rst;
    reg                    clk;
    reg  [PORTS-1:0]       push;
    reg  [WIDTH*PORTS-1:0] d;
    wire [PORTS-1:0]       full;
    wire [WIDTH-1:0]       q;
    reg                    stall;
    wire                   valid;
    wire [PORTS-1:0]       almost_full;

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

    reg [WIDTH-1:0] expected_lane [0:PORTS-1][0:63];
    integer lane_head [0:PORTS-1];
    integer lane_tail [0:PORTS-1];
    integer total_pushed;
    integer total_received;
    integer i, lane_id;

    always @(posedge clk) begin
        if (!rst && valid) begin
            lane_id = {24'd0, q[15:8]};
            if ((lane_id < 0) || (lane_id >= PORTS)) begin
                $display("ERROR: invalid lane_id %0d in output %0h", lane_id, q);
                $fatal(1);
            end
            if (lane_head[lane_id] >= lane_tail[lane_id]) begin
                $display("ERROR: unexpected output on lane %0d value %0h", lane_id, q);
                $fatal(1);
            end
            if (q !== expected_lane[lane_id][lane_head[lane_id]]) begin
                $display("ERROR: lane %0d mismatch got=%0h exp=%0h", lane_id, q, expected_lane[lane_id][lane_head[lane_id]]);
                $fatal(1);
            end
            lane_head[lane_id] = lane_head[lane_id] + 1;
            total_received = total_received + 1;
        end
    end

    initial begin
        #100000;
        $display("ERROR: arbiter_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst            = 1'b1;
        push           = 0;
        d              = 0;
        stall          = 1'b0;
        total_pushed   = 0;
        total_received = 0;
        for (i = 0; i < PORTS; i = i + 1) begin
            lane_head[i] = 0;
            lane_tail[i] = 0;
        end

        repeat (4) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);

        // Burst push simultaneously on all lanes
        for (i = 0; i < 8; i = i + 1) begin
            for (lane_id = 0; lane_id < PORTS; lane_id = lane_id + 1) begin
                if (!full[lane_id]) begin
                    push[lane_id] = 1'b1;
                    d[lane_id*WIDTH +: WIDTH] = {lane_id[7:0], i[7:0]};
                    expected_lane[lane_id][lane_tail[lane_id]] = {lane_id[7:0], i[7:0]};
                    lane_tail[lane_id] = lane_tail[lane_id] + 1;
                    total_pushed = total_pushed + 1;
                end else begin
                    push[lane_id] = 1'b0;
                end
            end
            @(negedge clk);
        end
        push = 0;

        // Exercise stall backpressure during drain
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
