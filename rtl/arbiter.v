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
    parameter WIDTH                 = 8,
    parameter PORTS                 = 8,
    parameter FIFO_DEPTH            = 32,
    parameter ALMOST_FULL_THRESHOLD = 1,
    localparam PORTS_ADDR_WIDTH     = $clog2(PORTS)
) (
    input  wire                    rst,
    input  wire                    clk,
    input  wire [PORTS-1:0]        push,
    input  wire [WIDTH*PORTS-1:0]  d,
    output wire [PORTS-1:0]        full,
    output reg  [WIDTH-1:0]        q,
    input  wire                    stall,
    output wire                    valid,
    output wire [PORTS-1:0]        almost_full
);

    wire [PORTS-1:0] almost_empty;
    reg  [PORTS-1:0] pop;
    wire [PORTS-1:0] empty;
    wire [WIDTH-1:0] fifo_q [0:PORTS-1];
    wire [WIDTH-1:0] fifo_d [0:PORTS-1];

    genvar lane;
    generate
        for (lane = 0; lane < PORTS; lane = lane + 1) begin : fifo_generate
            assign fifo_d[lane] = d[lane*WIDTH +: WIDTH];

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
                .d(fifo_d[lane]),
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
    endgenerate

    reg [PORTS_ADDR_WIDTH-1:0] processing;
    reg [PORTS_ADDR_WIDTH-1:0] next_processing;
    reg [PORTS_ADDR_WIDTH-1:0] prev_processing;

    always @* begin
        pop = {PORTS{1'b0}};
        next_processing = processing;
        if (!empty[processing] && !stall) begin
            pop[processing] = 1'b1;
        end
        if (almost_empty[processing]) begin
            next_processing = processing + 1'b1;
        end
        if (rst) begin
            next_processing = {PORTS_ADDR_WIDTH{1'b0}};
        end
    end

    reg r_valid;
    reg r_valid2;

    always @(posedge clk) begin
        if (rst) begin
            processing      <= {PORTS_ADDR_WIDTH{1'b0}};
            prev_processing <= {PORTS_ADDR_WIDTH{1'b0}};
            r_valid         <= 1'b0;
            r_valid2        <= 1'b0;
            q               <= {WIDTH{1'b0}};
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
