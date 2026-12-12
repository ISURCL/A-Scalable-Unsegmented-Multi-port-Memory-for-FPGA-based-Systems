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
    parameter int PORTS          = 8,
    parameter int WIDTH          = 64,
    parameter int FRAGMENT_DEPTH = 512,
    localparam int DEPTH         = FRAGMENT_DEPTH * PORTS,
    localparam int ADDR_WIDTH    = $clog2(DEPTH)
) (
    input  logic                            rst,
    input  logic                            clk,
    input  logic [PORTS-1:0]                rd_en,
    input  logic [PORTS-1:0]                wr_en,
    input  logic [PORTS-1:0][WIDTH-1:0]     d,
    output logic [PORTS-1:0][WIDTH-1:0]     q,
    input  logic [PORTS-1:0][ADDR_WIDTH-1:0] addr,
    input  logic [PORTS-1:0]                stall,
    output logic [PORTS-1:0]                valid,
    output logic [PORTS-1:0]                full
);

    logic [WIDTH-1:0] ram [0:DEPTH-1];

    always_ff @(posedge clk) begin
        if (rst) begin
            valid <= '0;
            q     <= '0;
        end else begin
            valid <= rd_en;
            for (int i = 0; i < PORTS; i++) begin
                if (wr_en[i]) begin
                    ram[addr[i]] <= d[i];
                end
                q[i] <= ram[addr[i]];
            end
        end
    end

    assign full = stall;

endmodule
