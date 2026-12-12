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

module reorder_queue #(
    parameter WIDTH             = 64,
    parameter DEPTH             = 64,
    parameter D_INDEX_LOCATION  = 0,
    localparam ADDR_DEPTH_WIDTH = $clog2(DEPTH)
) (
    input  wire                        rst,
    input  wire                        clk,
    input  wire                        increment,
    output wire [ADDR_DEPTH_WIDTH:0]   index_tag,
    output wire                        full,
    input  wire                        wr_en,
    input  wire [WIDTH-1:0]            d,
    output reg  [WIDTH-1:0]            q,
    output reg                         valid,
    input  wire                        stall
);

    localparam [0:0] STEADY_STATE = 1'b0;
    localparam [0:0] RESET_STATE  = 1'b1;

    reg r_rst;
    always @(posedge clk) begin
        r_rst <= rst;
    end

    reg [ADDR_DEPTH_WIDTH:0] beg_ptr;
    reg [ADDR_DEPTH_WIDTH:0] end_ptr;
    reg [WIDTH-1:0]          ram [0:DEPTH-1];
    reg [DEPTH-1:0]          occupancy_array;
    reg                      state;

    reg                        occupancy_array_wr_en;
    reg                        occupancy_array_d;
    reg [ADDR_DEPTH_WIDTH-1:0] occupancy_array_addr_a;
    wire [ADDR_DEPTH_WIDTH-1:0] occupancy_array_addr_b;
    wire                       occupancy_array_q;

    assign occupancy_array_addr_b = beg_ptr[ADDR_DEPTH_WIDTH-1:0];
    assign occupancy_array_q      = occupancy_array[occupancy_array_addr_b];

    always @(posedge clk) begin
        if (occupancy_array_wr_en) begin
            occupancy_array[occupancy_array_addr_a] <= occupancy_array_d;
        end
    end

    always @(posedge clk) begin
        if (wr_en) begin
            ram[d[D_INDEX_LOCATION +: ADDR_DEPTH_WIDTH]] <= d;
        end
        q <= ram[beg_ptr[ADDR_DEPTH_WIDTH-1:0]];
    end

    initial begin
        state   = RESET_STATE;
        beg_ptr = {(ADDR_DEPTH_WIDTH+1){1'b0}};
        end_ptr = {{ADDR_DEPTH_WIDTH{1'b0}}, 1'b1};
        valid   = 1'b0;
        q       = {WIDTH{1'b0}};
    end

    always @(posedge clk) begin
        valid <= 1'b0;
        if (r_rst) begin
            state   <= RESET_STATE;
            beg_ptr <= {(ADDR_DEPTH_WIDTH+1){1'b0}};
            end_ptr <= {{ADDR_DEPTH_WIDTH{1'b0}}, 1'b1};
        end else if (state == RESET_STATE) begin
            beg_ptr <= {(ADDR_DEPTH_WIDTH+1){1'b0}};
            if (end_ptr == {(ADDR_DEPTH_WIDTH+1){1'b0}}) begin
                state <= STEADY_STATE;
            end else begin
                end_ptr <= end_ptr + 1'b1;
            end
        end else begin
            if (increment) begin
                end_ptr <= end_ptr + 1'b1;
            end
            if ((beg_ptr[ADDR_DEPTH_WIDTH] == occupancy_array_q) && !stall) begin
                valid   <= 1'b1;
                beg_ptr <= beg_ptr + 1'b1;
            end
        end
    end

    always @* begin
        if (state == RESET_STATE) begin
            occupancy_array_d      = 1'b1;
            occupancy_array_addr_a = end_ptr[ADDR_DEPTH_WIDTH-1:0];
            occupancy_array_wr_en  = 1'b1;
        end else begin
            occupancy_array_d      = d[D_INDEX_LOCATION + ADDR_DEPTH_WIDTH];
            occupancy_array_addr_a = d[D_INDEX_LOCATION +: ADDR_DEPTH_WIDTH];
            occupancy_array_wr_en  = wr_en;
        end
    end

    assign index_tag = end_ptr;
    assign full      = r_rst || (state != STEADY_STATE) ||
                       ((beg_ptr[ADDR_DEPTH_WIDTH-1:0] == end_ptr[ADDR_DEPTH_WIDTH-1:0]) &&
                        (beg_ptr[ADDR_DEPTH_WIDTH] != end_ptr[ADDR_DEPTH_WIDTH]));

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!r_rst && (state == STEADY_STATE) && full && increment) begin
            $display("ERROR: %0t, %m OVERFLOW", $time);
            $fatal(1);
        end
    end
`endif

endmodule
