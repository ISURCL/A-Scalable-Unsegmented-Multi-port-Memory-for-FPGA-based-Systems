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

module arbiter #(
    parameter int WIDTH                 = 8,
    parameter int PORTS                 = 8,
    parameter int FIFO_DEPTH            = 32,
    parameter int ALMOST_FULL_THRESHOLD = 1,
    localparam int PORTS_ADDR_WIDTH     = $clog2(PORTS)
) (
    input  logic                         rst,
    input  logic                         clk,
    input  logic [PORTS-1:0]             push,
    input  logic [PORTS-1:0][WIDTH-1:0]  d,
    output logic [PORTS-1:0]             full,
    output logic [WIDTH-1:0]             q,
    input  logic                         stall,
    output logic                         valid,
    output logic [PORTS-1:0]             almost_full
);

    logic [PORTS-1:0] almost_empty;
    logic [PORTS-1:0] pop;
    logic [PORTS-1:0] empty;
    logic [WIDTH-1:0] fifo_q [0:PORTS-1];

    for (genvar lane = 0; lane < PORTS; lane++) begin : fifo_generate
        std_fifo #(
            .WIDTH(WIDTH),
            .DEPTH(FIFO_DEPTH),
            .ALMOST_EMPTY_COUNT(1),
            .ALMOST_FULL_COUNT(ALMOST_FULL_THRESHOLD)
        ) fifo (
            .rst(rst),
            .clk(clk),
            .push(push[lane]),
            .pop(pop[lane]),
            .d(d[lane]),
            .q(fifo_q[lane]),
            .full(full[lane]),
            .empty(empty[lane]),
            /* verilator lint_off PINCONNECTEMPTY */
            .count(),
            /* verilator lint_on PINCONNECTEMPTY */
            .almost_empty(almost_empty[lane]),
            .almost_full(almost_full[lane])
        );
    end

    logic [PORTS_ADDR_WIDTH-1:0] processing;
    logic [PORTS_ADDR_WIDTH-1:0] next_processing;
    logic [PORTS_ADDR_WIDTH-1:0] prev_processing;

    always_comb begin
        pop = '0;
        next_processing = processing;
        if (!empty[processing] && !stall) begin
            pop[processing] = 1'b1;
        end
        if (almost_empty[processing]) begin
            next_processing = processing + 1'b1;
        end
        if (rst) begin
            next_processing = '0;
        end
    end

    logic r_valid;
    logic r_valid2;

    always_ff @(posedge clk) begin
        if (rst) begin
            processing      <= '0;
            prev_processing <= '0;
            r_valid         <= 1'b0;
            r_valid2        <= 1'b0;
            q               <= '0;
        end else begin
            processing      <= next_processing;
            prev_processing <= processing;
            q               <= fifo_q[prev_processing];
            r_valid         <= |pop;
            r_valid2        <= r_valid;
        end
    end

    assign valid = r_valid2;

endmodule
