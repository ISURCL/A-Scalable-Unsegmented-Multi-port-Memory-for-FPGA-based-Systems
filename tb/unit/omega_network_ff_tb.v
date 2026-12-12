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

module omega_network_ff_tb;
    localparam WIDTH            = 16;
    localparam PORTS            = 8;
    localparam ADDR_WIDTH_PORTS = $clog2(PORTS);
    localparam LATENCY          = 2 * ADDR_WIDTH_PORTS;

    reg                         clk;
    reg  [PORTS-1:0]            push;
    reg  [PORTS*WIDTH-1:0]      d_in;
    wire [PORTS-1:0]            valid;
    wire [PORTS*WIDTH-1:0]      d_out;
    reg  [ADDR_WIDTH_PORTS-1:0] control;

    omega_network_ff #(
        .WIDTH(WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS)
    ) dut (
        .clk(clk),
        .push(push),
        .d_in(d_in),
        .valid(valid),
        .d_out(d_out),
        .control(control)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    reg [ADDR_WIDTH_PORTS-1:0] ctrl_pipe [0:LATENCY];
    reg [ADDR_WIDTH_PORTS-1:0] active_ctrl;
    reg                        checking;
    integer i, j, cycle, checked;

    always @(posedge clk) begin
        ctrl_pipe[0] <= active_ctrl;
        for (j = 0; j < LATENCY; j = j + 1) begin
            ctrl_pipe[j+1] <= ctrl_pipe[j];
        end
    end

    always @* begin
        control[ADDR_WIDTH_PORTS-1] = active_ctrl[ADDR_WIDTH_PORTS-1];
        for (j = 1; j < ADDR_WIDTH_PORTS; j = j + 1) begin
            control[ADDR_WIDTH_PORTS-1-j] = ctrl_pipe[2*j - 1][ADDR_WIDTH_PORTS-1-j];
        end
    end

    initial begin
        #100000;
        $display("ERROR: omega_network_ff_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        push        = 0;
        d_in        = 0;
        active_ctrl = 0;
        checking    = 1'b0;
        checked     = 0;
        for (i = 0; i <= LATENCY; i = i + 1) begin
            ctrl_pipe[i] = 0;
        end

        repeat (LATENCY + 2) @(negedge clk);
        checking = 1'b1;

        for (cycle = 0; cycle < 32; cycle = cycle + 1) begin
            active_ctrl = cycle[ADDR_WIDTH_PORTS-1:0];
            push        = {PORTS{1'b1}};
            for (i = 0; i < PORTS; i = i + 1) begin
                d_in[i*WIDTH +: WIDTH] = {{(WIDTH-8-ADDR_WIDTH_PORTS){1'b0}}, active_ctrl, i[7:0]};
            end
            @(negedge clk);
        end
        push = 0;
        repeat (LATENCY + 4) @(negedge clk);

        if (checked != 32 * PORTS) begin
            $display("ERROR: expected %0d routed outputs, checked %0d", 32 * PORTS, checked);
            $fatal(1);
        end

        $display("PASS: omega_network_ff_tb (%0d routings verified)", checked);
        $finish;
    end

    always @(posedge clk) begin
        if (checking) begin
            for (i = 0; i < PORTS; i = i + 1) begin
                if (valid[i]) begin
                    if (d_out[i*WIDTH +: 8] !== (i[7:0] ^ {{(8-ADDR_WIDTH_PORTS){1'b0}}, d_out[i*WIDTH + 8 +: ADDR_WIDTH_PORTS]})) begin
                        $display("ERROR: port %0d got src=%0d ctrl=%0d", i, d_out[i*WIDTH +: 8], d_out[i*WIDTH + 8 +: ADDR_WIDTH_PORTS]);
                        $fatal(1);
                    end
                    checked = checked + 1;
                end
            end
        end
    end

endmodule
