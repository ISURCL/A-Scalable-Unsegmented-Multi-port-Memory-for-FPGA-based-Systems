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

module multi_port_memory_gold #(
    parameter PORTS          = 8,
    parameter WIDTH          = 64,
    parameter FRAGMENT_DEPTH = 512,
    localparam DEPTH         = FRAGMENT_DEPTH * PORTS,
    localparam ADDR_WIDTH    = $clog2(DEPTH)
) (
    input  wire                        rst,
    input  wire                        clk,
    input  wire [PORTS-1:0]            rd_en,
    input  wire [PORTS-1:0]            wr_en,
    input  wire [PORTS*WIDTH-1:0]      d,
    output wire [PORTS*WIDTH-1:0]      q,
    input  wire [PORTS*ADDR_WIDTH-1:0] addr,
    input  wire [PORTS-1:0]            stall,
    output reg  [PORTS-1:0]            valid,
    output wire [PORTS-1:0]            full
);

    wire [ADDR_WIDTH-1:0] addr_2d [0:PORTS-1];
    wire [WIDTH-1:0]      d_2d    [0:PORTS-1];
    reg  [WIDTH-1:0]      q_2d    [0:PORTS-1];
    reg  [WIDTH-1:0]      ram     [0:DEPTH-1];

    genvar g;
    generate
        for (g = 0; g < PORTS; g = g + 1) begin : port_gen
            assign addr_2d[g]          = addr[g*ADDR_WIDTH +: ADDR_WIDTH];
            assign d_2d[g]             = d[g*WIDTH +: WIDTH];
            assign q[g*WIDTH +: WIDTH] = q_2d[g];
        end
    endgenerate

    integer i;
    always @(posedge clk) begin
        if (rst) begin
            valid <= {PORTS{1'b0}};
            for (i = 0; i < PORTS; i = i + 1) begin
                q_2d[i] <= {WIDTH{1'b0}};
            end
        end else begin
            valid <= rd_en;
            for (i = 0; i < PORTS; i = i + 1) begin
                if (wr_en[i]) begin
                    ram[addr_2d[i]] <= d_2d[i];
                end
                q_2d[i] <= ram[addr_2d[i]];
            end
        end
    end

    assign full = stall;

endmodule
