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

module std_fifo #(
    parameter int WIDTH              = 8,
    parameter int DEPTH              = 32,
    parameter int ALMOST_EMPTY_COUNT = 1,
    parameter int ALMOST_FULL_COUNT  = 1,
    localparam int DEPTH_ADDR_WIDTH  = $clog2(DEPTH)
) (
    input  logic                      rst,
    input  logic                      clk,
    input  logic                      push,
    input  logic                      pop,
    input  logic [WIDTH-1:0]          d,
    output logic [WIDTH-1:0]          q,
    output logic                      full,
    output logic                      empty,
    output logic [DEPTH_ADDR_WIDTH:0] count,
    output logic                      almost_empty,
    output logic                      almost_full
);

    localparam int AE_THRESH_INT = 1 + ALMOST_EMPTY_COUNT;
    localparam int AF_THRESH_INT = DEPTH - 1 - ALMOST_FULL_COUNT;
    localparam logic [DEPTH_ADDR_WIDTH:0] AE_THRESH = AE_THRESH_INT[DEPTH_ADDR_WIDTH:0];
    localparam logic [DEPTH_ADDR_WIDTH:0] AF_THRESH = AF_THRESH_INT[DEPTH_ADDR_WIDTH:0];

    logic [DEPTH_ADDR_WIDTH:0] r_end;
    logic [DEPTH_ADDR_WIDTH:0] r_beg;
    logic [WIDTH-1:0]          ram [0:DEPTH-1];

    always_ff @(posedge clk) begin
        if (rst) begin
            r_end <= '0;
            r_beg <= '0;
            q     <= '0;
        end else begin
            q <= ram[r_end[DEPTH_ADDR_WIDTH-1:0]];
            if (pop) begin
                r_end <= r_end + 1'b1;
            end
            if (push) begin
                r_beg <= r_beg + 1'b1;
                ram[r_beg[DEPTH_ADDR_WIDTH-1:0]] <= d;
            end
        end
    end

    assign empty = (r_end == r_beg);
    assign full  = (r_end[DEPTH_ADDR_WIDTH-1:0] == r_beg[DEPTH_ADDR_WIDTH-1:0]) &&
                   (r_end[DEPTH_ADDR_WIDTH] != r_beg[DEPTH_ADDR_WIDTH]);
    assign count = r_beg - r_end;
    assign almost_empty = (count < AE_THRESH);
    assign almost_full  = (count > AF_THRESH);

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (!rst) begin
            if (full && push) begin
                $display("ERROR: %0t Overflow at %m", $time);
                $fatal(1);
            end
            if (empty && pop) begin
                $display("ERROR: %0t Underflow at %m", $time);
                $fatal(1);
            end
        end
    end
`endif

endmodule
