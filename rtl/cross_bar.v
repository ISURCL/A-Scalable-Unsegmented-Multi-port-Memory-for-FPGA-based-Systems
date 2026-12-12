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
    parameter WIDTH                 = 8,
    parameter IN_PORTS              = 8,
    parameter OUT_PORTS             = IN_PORTS,
    parameter FIFO_DEPTH            = 32,
    parameter OUT_PORT_ADDR_LSB     = 0,
    parameter ALMOST_FULL_THRESHOLD = 1,
    localparam OUT_PORTS_ADDR_WIDTH = $clog2(OUT_PORTS)
) (
    input  wire                        rst,
    input  wire                        clk,
    input  wire [IN_PORTS-1:0]         wr_en,
    input  wire [WIDTH*IN_PORTS-1:0]   d,
    output reg  [IN_PORTS-1:0]         full,
    output wire [OUT_PORTS-1:0]        valid,
    output wire [WIDTH*OUT_PORTS-1:0]  q,
    input  wire [OUT_PORTS-1:0]        stall,
    output reg  [IN_PORTS-1:0]         almost_full
);

    wire [WIDTH-1:0]    d_internal [0:IN_PORTS-1];
    wire [WIDTH-1:0]    q_internal [0:OUT_PORTS-1];
    reg  [IN_PORTS-1:0] wr_en_internal [0:OUT_PORTS-1];
    wire [IN_PORTS-1:0] full_internal [0:OUT_PORTS-1];
    wire [IN_PORTS-1:0] almost_full_internal [0:OUT_PORTS-1];

    integer i, j;

    genvar in_lane, out_lane;
    generate
        for (in_lane = 0; in_lane < IN_PORTS; in_lane = in_lane + 1) begin : gen_in_unpack
            assign d_internal[in_lane] = d[in_lane*WIDTH +: WIDTH];
        end

        for (out_lane = 0; out_lane < OUT_PORTS; out_lane = out_lane + 1) begin : gen_arbiter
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
                .q(q_internal[out_lane]),
                .stall(stall[out_lane]),
                .valid(valid[out_lane]),
                .almost_full(almost_full_internal[out_lane])
            );

            assign q[out_lane*WIDTH +: WIDTH] = q_internal[out_lane];
        end
    endgenerate

    always @* begin
        for (i = 0; i < OUT_PORTS; i = i + 1) begin
            wr_en_internal[i] = {IN_PORTS{1'b0}};
        end
        for (i = 0; i < IN_PORTS; i = i + 1) begin
            if (wr_en[i]) begin
                wr_en_internal[d_internal[i][OUT_PORT_ADDR_LSB +: OUT_PORTS_ADDR_WIDTH]][i] = 1'b1;
            end
        end
    end

    always @* begin
        for (j = 0; j < IN_PORTS; j = j + 1) begin
            full[j]        = 1'b0;
            almost_full[j] = 1'b0;
            for (i = 0; i < OUT_PORTS; i = i + 1) begin
                full[j]        = full[j]        | full_internal[i][j];
                almost_full[j] = almost_full[j] | almost_full_internal[i][j];
            end
        end
    end

endmodule
