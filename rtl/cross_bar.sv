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

module cross_bar #(
    parameter int WIDTH                 = 8,
    parameter int IN_PORTS              = 8,
    parameter int OUT_PORTS             = IN_PORTS,
    parameter int FIFO_DEPTH            = 32,
    parameter int OUT_PORT_ADDR_LSB     = 0,
    parameter int ALMOST_FULL_THRESHOLD = 1,
    localparam int OUT_PORTS_ADDR_WIDTH = $clog2(OUT_PORTS)
) (
    input  logic                            rst,
    input  logic                            clk,
    input  logic [IN_PORTS-1:0]             wr_en,
    input  logic [IN_PORTS-1:0][WIDTH-1:0]  d,
    output logic [IN_PORTS-1:0]             full,
    output logic [OUT_PORTS-1:0]            valid,
    output logic [OUT_PORTS-1:0][WIDTH-1:0] q,
    input  logic [OUT_PORTS-1:0]            stall,
    output logic [IN_PORTS-1:0]             almost_full
);

    logic [IN_PORTS-1:0] wr_en_internal       [0:OUT_PORTS-1];
    logic [IN_PORTS-1:0] full_internal        [0:OUT_PORTS-1];
    logic [IN_PORTS-1:0] almost_full_internal [0:OUT_PORTS-1];

    for (genvar out_lane = 0; out_lane < OUT_PORTS; out_lane++) begin : gen_arbiter
        arbiter #(
            .WIDTH(WIDTH),
            .PORTS(IN_PORTS),
            .FIFO_DEPTH(FIFO_DEPTH),
            .ALMOST_FULL_THRESHOLD(ALMOST_FULL_THRESHOLD)
        ) arb (
            .rst(rst),
            .clk(clk),
            .push(wr_en_internal[out_lane]),
            .d(d),
            .full(full_internal[out_lane]),
            .q(q[out_lane]),
            .stall(stall[out_lane]),
            .valid(valid[out_lane]),
            .almost_full(almost_full_internal[out_lane])
        );
    end

    always_comb begin
        for (int i = 0; i < OUT_PORTS; i++) begin
            wr_en_internal[i] = '0;
        end
        for (int i = 0; i < IN_PORTS; i++) begin
            if (wr_en[i]) begin
                wr_en_internal[d[i][OUT_PORT_ADDR_LSB +: OUT_PORTS_ADDR_WIDTH]][i] = 1'b1;
            end
        end
    end

    always_comb begin
        for (int j = 0; j < IN_PORTS; j++) begin
            full[j]        = 1'b0;
            almost_full[j] = 1'b0;
            for (int i = 0; i < OUT_PORTS; i++) begin
                full[j]        = full[j]        | full_internal[i][j];
                almost_full[j] = almost_full[j] | almost_full_internal[i][j];
            end
        end
    end

endmodule
