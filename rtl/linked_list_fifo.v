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

module linked_list_fifo #(
    parameter WIDTH                    = 8,
    parameter DEPTH                    = 32,
    parameter FIFOS                    = 8,
    parameter GEN_COUNTERS             = 1,
    parameter GEN_EMPTY_CHECK          = 1,
    parameter GEN_OVERFLOW_PROTECTION  = 1,
    parameter GEN_UNDERFLOW_PROTECTION = 1,
    localparam LOG2_FIFOS              = $clog2(FIFOS),
    localparam LOG2_DEPTH              = $clog2(DEPTH)
) (
    input  wire                        rst,
    input  wire                        clk,
    input  wire                        push,
    input  wire [LOG2_FIFOS-1:0]       push_fifo,
    input  wire                        pop,
    input  wire [LOG2_FIFOS-1:0]       pop_fifo,
    input  wire [WIDTH-1:0]            d,
    output wire [WIDTH-1:0]            q,
    output wire                        empty,
    output wire                        full,
    output wire [LOG2_DEPTH*FIFOS-1:0] count,
    output wire                        almost_full,
    output reg  [LOG2_DEPTH:0]         free_count,
    input  wire [LOG2_FIFOS-1:0]       empty_check_fifo,
    output wire                        empty_check2
);

    localparam [1:0] RST_PTRS  = 2'd0;
    localparam [1:0] RST_LINKS = 2'd1;
    localparam [1:0] STEADY    = 2'd2;
    localparam [LOG2_DEPTH:0] TWO = 2;

    reg [1:0]          state;
    reg [LOG2_DEPTH:0] rst_cnt;

    wire steady = !rst && (state == STEADY);
    wire pop_internal;
    wire push_internal;

    generate
        if (GEN_UNDERFLOW_PROTECTION) begin : gen_underflow_protection
            assign pop_internal = steady && pop && !empty;
        end else begin : gen_no_underflow_protection
            assign pop_internal = steady && pop;
        end

        if (GEN_OVERFLOW_PROTECTION) begin : gen_overflow_protection
            assign push_internal = steady && push && !full;
        end else begin : gen_no_overflow_protection
            assign push_internal = steady && push;
        end
    endgenerate

    genvar g;
    integer i;
    generate
        if (GEN_COUNTERS) begin : assign_count0
            reg [LOG2_DEPTH-1:0] count_internal [0:FIFOS-1];

            for (g = 0; g < FIFOS; g = g + 1) begin : assign_count
                assign count[g*LOG2_DEPTH +: LOG2_DEPTH] = count_internal[g];
            end

            initial begin
                for (i = 0; i < FIFOS; i = i + 1) begin
                    count_internal[i] = {LOG2_DEPTH{1'b0}};
                end
            end

            always @(posedge clk) begin
                if (rst) begin
                    // Cleared progressively during RST_PTRS
                end else if (state == RST_PTRS) begin
                    count_internal[rst_cnt[LOG2_FIFOS-1:0]] <= {LOG2_DEPTH{1'b0}};
                end else if (state == STEADY) begin
                    if (pop_internal && push_internal && (push_fifo == pop_fifo)) begin
                        // Net count unchanged
                    end else begin
                        if (pop_internal) begin
                            count_internal[pop_fifo] <= count_internal[pop_fifo] - 1'b1;
                        end
                        if (push_internal) begin
                            count_internal[push_fifo] <= count_internal[push_fifo] + 1'b1;
                        end
                    end
                end
            end
        end else begin : assign_count_zero
            assign count = {(LOG2_DEPTH*FIFOS){1'b0}};
        end
    endgenerate

    reg [WIDTH-1:0]      ram [0:DEPTH-1];
    reg [LOG2_DEPTH:0]   linked_ram [0:DEPTH-1];

    reg                  ram_we;
    reg                  linked_we;
    reg [LOG2_DEPTH-1:0] ram_addr_a;
    reg [LOG2_DEPTH-1:0] ram_addr_b;
    reg [WIDTH-1:0]      ram_q;
    reg [LOG2_DEPTH:0]   linked_ram_d;

    reg [LOG2_DEPTH-1:0] r_beg [0:FIFOS-1];
    reg [LOG2_DEPTH-1:0] r_end [0:FIFOS-1];
    reg [LOG2_DEPTH-1:0] beg_next;
    reg [LOG2_DEPTH-1:0] end_next;
    reg [LOG2_FIFOS-1:0] beg_ptr;
    reg [LOG2_FIFOS-1:0] end_ptr;
    reg [LOG2_DEPTH:0]   free;
    reg [LOG2_DEPTH:0]   next_free;
    reg                  beg_we;
    reg                  end_we;

    initial begin
        state      = RST_PTRS;
        rst_cnt    = {(LOG2_DEPTH+1){1'b0}};
        free       = FIFOS[LOG2_DEPTH:0];
        free_count = DEPTH[LOG2_DEPTH:0] - FIFOS[LOG2_DEPTH:0];
        ram_q      = {WIDTH{1'b0}};
        for (i = 0; i < DEPTH; i = i + 1) begin
            linked_ram[i] = i[LOG2_DEPTH:0] + 1'b1;
        end
        for (i = 0; i < FIFOS; i = i + 1) begin
            r_beg[i] = i[LOG2_DEPTH-1:0];
            r_end[i] = i[LOG2_DEPTH-1:0];
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            state      <= RST_PTRS;
            rst_cnt    <= {(LOG2_DEPTH+1){1'b0}};
            free       <= FIFOS[LOG2_DEPTH:0];
            free_count <= DEPTH[LOG2_DEPTH:0] - FIFOS[LOG2_DEPTH:0];
        end else begin
            case (state)
                RST_PTRS: begin
                    free       <= FIFOS[LOG2_DEPTH:0];
                    free_count <= DEPTH[LOG2_DEPTH:0] - FIFOS[LOG2_DEPTH:0];
                    if (rst_cnt == FIFOS[LOG2_DEPTH:0] - 1'b1) begin
                        state   <= RST_LINKS;
                        rst_cnt <= {(LOG2_DEPTH+1){1'b0}};
                    end else begin
                        rst_cnt <= rst_cnt + 1'b1;
                    end
                end
                RST_LINKS: begin
                    free       <= FIFOS[LOG2_DEPTH:0];
                    free_count <= DEPTH[LOG2_DEPTH:0] - FIFOS[LOG2_DEPTH:0];
                    if (rst_cnt == DEPTH[LOG2_DEPTH:0] - 1'b1) begin
                        state   <= STEADY;
                        rst_cnt <= {(LOG2_DEPTH+1){1'b0}};
                    end else begin
                        rst_cnt <= rst_cnt + 1'b1;
                    end
                end
                default: begin
                    free <= next_free;
                    if (pop_internal & push_internal) begin
                        // Free count unchanged
                    end else if (pop_internal) begin
                        free_count <= free_count + 1'b1;
                    end else if (push_internal) begin
                        free_count <= free_count - 1'b1;
                    end
                end
            endcase
        end
    end

    always @(posedge clk) begin
        if (ram_we) begin
            ram[ram_addr_a] <= d;
        end
        ram_q <= ram[ram_addr_b];
    end
    assign q = ram_q;

    always @(posedge clk) begin
        if (linked_we) begin
            linked_ram[ram_addr_a] <= linked_ram_d;
        end
    end
    wire [LOG2_DEPTH:0] linked_ram_q = linked_ram[ram_addr_b];

    always @(posedge clk) begin
        if (beg_we) begin
            r_beg[beg_ptr] <= beg_next;
        end
        if (end_we) begin
            r_end[end_ptr] <= end_next;
        end
    end

    wire [LOG2_DEPTH-1:0] beg_curr    = r_beg[beg_ptr];
    wire [LOG2_DEPTH-1:0] end_curr    = r_end[end_ptr];
    wire [LOG2_DEPTH-1:0] empty_check = r_end[beg_ptr];

    assign empty       = !steady || (empty_check == beg_curr);
    assign full        = !steady || free[LOG2_DEPTH];
    assign almost_full = !steady || (free_count < TWO);

    generate
        if (GEN_EMPTY_CHECK) begin : gen_empty_check
            wire [LOG2_DEPTH-1:0] empty_check_2_beg = r_beg[empty_check_fifo];
            wire [LOG2_DEPTH-1:0] empty_check_2_end = r_end[empty_check_fifo];
            assign empty_check2 = !steady || (empty_check_2_beg == empty_check_2_end);
        end else begin : gen_no_empty_check
            assign empty_check2 = 1'b1;
        end
    endgenerate

    always @* begin
        ram_we       = 1'b0;
        linked_we    = 1'b0;
        beg_next     = {LOG2_DEPTH{1'b0}};
        beg_we       = 1'b0;
        end_we       = 1'b0;
        end_next     = {LOG2_DEPTH{1'b0}};
        beg_ptr      = pop_fifo;
        end_ptr      = push_fifo;
        next_free    = free;
        ram_addr_a   = end_curr;
        ram_addr_b   = beg_curr;
        linked_ram_d = {(LOG2_DEPTH+1){1'b0}};

        if (state == RST_PTRS) begin
            beg_we   = 1'b1;
            end_we   = 1'b1;
            beg_ptr  = rst_cnt[LOG2_FIFOS-1:0];
            end_ptr  = rst_cnt[LOG2_FIFOS-1:0];
            beg_next = rst_cnt[LOG2_DEPTH-1:0];
            end_next = rst_cnt[LOG2_DEPTH-1:0];
        end else if (state == RST_LINKS) begin
            linked_we    = 1'b1;
            ram_addr_a   = rst_cnt[LOG2_DEPTH-1:0];
            linked_ram_d = rst_cnt + 1'b1;
        end else if (steady) begin
            if (push_internal && pop_internal) begin
                ram_we       = 1'b1;
                linked_we    = 1'b1;
                beg_we       = 1'b1;
                end_we       = 1'b1;
                ram_addr_a   = end_curr;
                linked_ram_d = {1'b0, beg_curr};
                end_ptr      = push_fifo;
                beg_ptr      = pop_fifo;
                end_next     = beg_curr;
                beg_next     = linked_ram_q[LOG2_DEPTH-1:0];
                ram_addr_b   = beg_curr;
            end else if (push_internal) begin
                ram_we       = 1'b1;
                linked_we    = 1'b1;
                end_we       = 1'b1;
                ram_addr_a   = end_curr;
                linked_ram_d = free;
                end_ptr      = push_fifo;
                end_next     = free[LOG2_DEPTH-1:0];
                ram_addr_b   = free[LOG2_DEPTH-1:0];
                next_free    = linked_ram_q;
            end else if (pop_internal) begin
                beg_we       = 1'b1;
                beg_next     = linked_ram_q[LOG2_DEPTH-1:0];
                ram_addr_b   = beg_curr;
                ram_addr_a   = beg_curr;
                next_free    = {1'b0, beg_curr};
                ram_we       = 1'b1;
                linked_we    = 1'b1;
                linked_ram_d = free;
            end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (steady && push && full) begin
            $display("ERROR: %0t Overflow at %m", $time);
            $fatal(1);
        end
    end
`endif

endmodule
