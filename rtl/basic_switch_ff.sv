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

module basic_switch_ff #(
    parameter int WIDTH = 64
) (
    input  logic             clk,
    input  logic [WIDTH-1:0] left_in,
    input  logic [WIDTH-1:0] right_in,
    (* keep = "true" *) output logic [WIDTH-1:0] left_out,
    (* keep = "true" *) output logic [WIDTH-1:0] right_out,
    input  logic             select
);

    (* keep = "true" *) logic [WIDTH-1:0] left_in_r;
    (* keep = "true" *) logic [WIDTH-1:0] right_in_r;
    logic select_r;

    initial begin
        left_in_r  = '0;
        right_in_r = '0;
        left_out   = '0;
        right_out  = '0;
        select_r   = 1'b0;
    end

    always_ff @(posedge clk) begin
        select_r   <= select;
        left_in_r  <= left_in;
        right_in_r <= right_in;
        left_out   <= select_r ? right_in_r : left_in_r;
        right_out  <= select_r ? left_in_r  : right_in_r;
    end

endmodule
