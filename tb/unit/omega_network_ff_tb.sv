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
    localparam int WIDTH            = 16;
    localparam int PORTS            = 8;
    localparam int ADDR_WIDTH_PORTS = $clog2(PORTS);
    localparam int LATENCY          = 2 * ADDR_WIDTH_PORTS;

    logic                        clk;
    logic [PORTS-1:0]            push;
    logic [PORTS-1:0][WIDTH-1:0] d_in;
    logic [PORTS-1:0]            valid;
    logic [PORTS-1:0][WIDTH-1:0] d_out;
    logic [ADDR_WIDTH_PORTS-1:0] control;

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

    logic [ADDR_WIDTH_PORTS-1:0] ctrl_pipe [0:LATENCY];
    logic [ADDR_WIDTH_PORTS-1:0] active_ctrl;
    logic                        checking;
    int checked;

    always @(posedge clk) begin
        ctrl_pipe[0] <= active_ctrl;
        for (int j = 0; j < LATENCY; j++) begin
            ctrl_pipe[j+1] <= ctrl_pipe[j];
        end
    end

    always_comb begin
        control[ADDR_WIDTH_PORTS-1] = active_ctrl[ADDR_WIDTH_PORTS-1];
        for (int j = 1; j < ADDR_WIDTH_PORTS; j++) begin
            control[ADDR_WIDTH_PORTS-1-j] = ctrl_pipe[2*j - 1][ADDR_WIDTH_PORTS-1-j];
        end
    end

    initial begin
        #100000;
        $display("ERROR: omega_network_ff_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        push        = '0;
        d_in        = '0;
        active_ctrl = '0;
        checking    = 1'b0;
        checked     = 0;
        for (int i = 0; i <= LATENCY; i++) begin
            ctrl_pipe[i] = '0;
        end

        repeat (LATENCY + 2) @(negedge clk);
        checking = 1'b1;

        for (int cycle = 0; cycle < 32; cycle++) begin
            active_ctrl = cycle[ADDR_WIDTH_PORTS-1:0];
            push        = '1;
            for (int i = 0; i < PORTS; i++) begin
                d_in[i] = {{(WIDTH-8-ADDR_WIDTH_PORTS){1'b0}}, active_ctrl, i[7:0]};
            end
            @(negedge clk);
        end
        push = '0;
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
            for (int i = 0; i < PORTS; i++) begin
                if (valid[i]) begin
                    if (d_out[i][7:0] !== (i[7:0] ^ {{(8-ADDR_WIDTH_PORTS){1'b0}}, d_out[i][8 +: ADDR_WIDTH_PORTS]})) begin
                        $display("ERROR: port %0d got src=%0d ctrl=%0d", i, d_out[i][7:0], d_out[i][8 +: ADDR_WIDTH_PORTS]);
                        $fatal(1);
                    end
                    checked++;
                end
            end
        end
    end

endmodule
