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

module simple_ram #(
    parameter WIDTH      = 64,
    parameter DEPTH      = 512,
    localparam ADDR_WIDTH = $clog2(DEPTH)
) (
    input  wire                  clk,
    input  wire                  wr_en,
    input  wire [WIDTH-1:0]      d,
    input  wire [ADDR_WIDTH-1:0] addr,
    output reg  [WIDTH-1:0]      q
);

    reg [WIDTH-1:0] ram [0:DEPTH-1];

    always @(posedge clk) begin
        if (wr_en) begin
            ram[addr] <= d;
        end
        q <= ram[addr];
    end

endmodule
