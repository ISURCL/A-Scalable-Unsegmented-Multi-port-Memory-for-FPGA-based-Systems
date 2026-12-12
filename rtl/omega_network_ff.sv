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
    parameter int WIDTH            = 8,
    parameter int IN_PORTS         = 8,
    parameter int OUT_PORTS        = IN_PORTS,
    localparam int ADDR_WIDTH_PORTS = $clog2(OUT_PORTS)
) (
    input  logic                            clk,
    input  logic [IN_PORTS-1:0]             push,
    input  logic [IN_PORTS-1:0][WIDTH-1:0]  d_in,
    output logic [OUT_PORTS-1:0]            valid,
    output logic [OUT_PORTS-1:0][WIDTH-1:0] d_out,
    input  logic [ADDR_WIDTH_PORTS-1:0]     control
);

    logic [WIDTH:0] stage [0:ADDR_WIDTH_PORTS][0:IN_PORTS-1];

    for (genvar g1 = 0; g1 < IN_PORTS; g1++) begin : generate_start
        assign stage[0][g1] = {d_in[g1], push[g1]};
    end

    for (genvar g1 = 0; g1 < ADDR_WIDTH_PORTS; g1++) begin : generate_stage
        for (genvar g2 = 0; g2 < IN_PORTS/2; g2++) begin : generate_switch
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

    for (genvar g1 = 0; g1 < OUT_PORTS; g1++) begin : generate_end
        assign {d_out[g1], valid[g1]} = stage[ADDR_WIDTH_PORTS][g1];
    end

endmodule
