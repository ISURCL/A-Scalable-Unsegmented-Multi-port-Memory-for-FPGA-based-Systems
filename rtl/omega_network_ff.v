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

module omega_network_ff #(
    parameter WIDTH            = 8,
    parameter IN_PORTS         = 8,
    parameter OUT_PORTS        = IN_PORTS,
    localparam ADDR_WIDTH_PORTS = $clog2(OUT_PORTS)
) (
    input  wire                        clk,
    input  wire [IN_PORTS-1:0]         push,
    input  wire [IN_PORTS*WIDTH-1:0]   d_in,
    output wire [OUT_PORTS-1:0]        valid,
    output wire [OUT_PORTS*WIDTH-1:0]  d_out,
    input  wire [ADDR_WIDTH_PORTS-1:0] control
);

    wire [WIDTH:0] stage [0:ADDR_WIDTH_PORTS][0:IN_PORTS-1];

    genvar g1, g2;
    generate
        for (g1 = 0; g1 < IN_PORTS; g1 = g1 + 1) begin : generate_start
            assign stage[0][g1][0]       = push[g1];
            assign stage[0][g1][WIDTH:1] = d_in[g1*WIDTH +: WIDTH];
        end

        for (g1 = 0; g1 < ADDR_WIDTH_PORTS; g1 = g1 + 1) begin : generate_stage
            for (g2 = 0; g2 < IN_PORTS/2; g2 = g2 + 1) begin : generate_switch
                basic_switch_ff #(
                    .WIDTH(WIDTH + 1)
                ) sw (
                    .clk(clk),
                    .left_in(stage[g1][g2]),
                    .right_in(stage[g1][g2 + IN_PORTS/2]),
                    .left_out(stage[g1+1][g2*2]),
                    .right_out(stage[g1+1][g2*2+1]),
                    .select(control[ADDR_WIDTH_PORTS-1-g1])
                );
            end
        end

        for (g1 = 0; g1 < OUT_PORTS; g1 = g1 + 1) begin : generate_end
            assign valid[g1]              = stage[ADDR_WIDTH_PORTS][g1][0];
            assign d_out[g1*WIDTH +: WIDTH] = stage[ADDR_WIDTH_PORTS][g1][WIDTH:1];
        end
    endgenerate

endmodule
