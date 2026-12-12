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

module omega_multi_port_memory #(
    parameter PORTS          = 8,
    parameter WIDTH          = 64,
    parameter FRAGMENT_DEPTH = 512,
    parameter REORDER_DEPTH  = 32,
    parameter FIFO_DEPTH     = REORDER_DEPTH,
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
    output wire [PORTS-1:0]            valid,
    output wire [PORTS-1:0]            full
);

    localparam PORTS_ADDR_WIDTH  = $clog2(PORTS);
    localparam BANK_ADDR_WIDTH   = ADDR_WIDTH - PORTS_ADDR_WIDTH;
    localparam REORDER_BITS      = $clog2(REORDER_DEPTH) + 1;
    localparam REQ_DATA_WIDTH    = (WIDTH > REORDER_BITS) ? WIDTH : REORDER_BITS;
    localparam LL_DATA_WIDTH     = REQ_DATA_WIDTH + BANK_ADDR_WIDTH + 1;
    localparam COUNTER_LL_STAGES = 1;
    localparam SEND_MIN_STAGES   = 2;
    localparam PIPE_DEPTH        = COUNTER_LL_STAGES + SEND_MIN_STAGES + 2 + 2 * PORTS_ADDR_WIDTH + 2 * (PORTS_ADDR_WIDTH - 1);

`ifndef SYNTHESIS
    initial begin
        if ((PORTS < 2) || ((PORTS & (PORTS - 1)) != 0)) begin
            $display("ERROR: %m PORTS (%0d) must be a power of 2 >= 2", PORTS);
            $fatal(1);
        end
        if ((FRAGMENT_DEPTH < 2) || ((FRAGMENT_DEPTH & (FRAGMENT_DEPTH - 1)) != 0)) begin
            $display("ERROR: %m FRAGMENT_DEPTH (%0d) must be a power of 2 >= 2", FRAGMENT_DEPTH);
            $fatal(1);
        end
        if ((REORDER_DEPTH < 4) || ((REORDER_DEPTH & (REORDER_DEPTH - 1)) != 0)) begin
            $display("ERROR: %m REORDER_DEPTH (%0d) must be a power of 2 >= 4", REORDER_DEPTH);
            $fatal(1);
        end
        if ((FIFO_DEPTH <= PORTS) || ((FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0)) begin
            $display("ERROR: %m FIFO_DEPTH (%0d) must be a power of 2 > PORTS (%0d)", FIFO_DEPTH, PORTS);
            $fatal(1);
        end
    end
`endif

    integer i;
    genvar g;

    reg r_rst;
    always @(posedge clk) begin
        r_rst <= rst;
    end

    wire [PORTS-1:0] reorder_full;
    wire [PORTS-1:0] linked_fifo_full;
    wire [PORTS-1:0] linked_fifo_almost_full;

    assign full = reorder_full | linked_fifo_almost_full;

    // -------------------------------------------------------------------------
    // Reorder Queues & Input Request Registration
    // -------------------------------------------------------------------------
    reg  [PORTS-1:0]            send_reorder_valid;
    reg  [PORTS-1:0]            send_reorder_write;
    reg  [PORTS_ADDR_WIDTH-1:0] send_reorder_addr_low  [0:PORTS-1];
    reg  [BANK_ADDR_WIDTH-1:0]  send_reorder_addr_high [0:PORTS-1];
    reg  [REQ_DATA_WIDTH-1:0]   send_reorder_data      [0:PORTS-1];

    wire [REORDER_BITS-1:0]       index_tag              [0:PORTS-1];
    wire [WIDTH+REORDER_BITS-1:0] recv_min_stage_data    [0:PORTS-1];
    wire [PORTS-1:0]              recv_min_stage_valid;
    wire [WIDTH+REORDER_BITS-1:0] recv_reorder_stage_data [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : generate_reorder
            reorder_queue #(
                .WIDTH(WIDTH + REORDER_BITS),
                .DEPTH(REORDER_DEPTH),
                .D_INDEX_LOCATION(0)
            ) rq (
                .rst(r_rst),
                .clk(clk),
                .increment(rd_en[g] && !r_rst),
                .index_tag(index_tag[g]),
                .full(reorder_full[g]),
                .wr_en(recv_min_stage_valid[g]),
                .d(recv_min_stage_data[g]),
                .q(recv_reorder_stage_data[g]),
                .valid(valid[g]),
                .stall(stall[g])
            );

            assign q[g*WIDTH +: WIDTH] = recv_reorder_stage_data[g][REORDER_BITS +: WIDTH];
        end
    endgenerate

    always @(posedge clk) begin
        if (r_rst) begin
            send_reorder_valid <= {PORTS{1'b0}};
            send_reorder_write <= {PORTS{1'b0}};
            for (i = 0; i < PORTS; i = i + 1) begin
                send_reorder_addr_low[i]  <= {PORTS_ADDR_WIDTH{1'b0}};
                send_reorder_addr_high[i] <= {BANK_ADDR_WIDTH{1'b0}};
                send_reorder_data[i]      <= {REQ_DATA_WIDTH{1'b0}};
            end
        end else begin
            for (i = 0; i < PORTS; i = i + 1) begin
                send_reorder_valid[i]     <= rd_en[i] || wr_en[i];
                send_reorder_write[i]     <= wr_en[i];
                send_reorder_addr_low[i]  <= addr[i*ADDR_WIDTH +: PORTS_ADDR_WIDTH];
                send_reorder_addr_high[i] <= addr[i*ADDR_WIDTH + PORTS_ADDR_WIDTH +: BANK_ADDR_WIDTH];
                send_reorder_data[i]      <= {REQ_DATA_WIDTH{1'b0}};
                if (wr_en[i]) begin
                    send_reorder_data[i][WIDTH-1:0] <= d[i*WIDTH +: WIDTH];
                end else if (rd_en[i]) begin
                    send_reorder_data[i][REORDER_BITS-1:0] <= index_tag[i];
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Per-Port Linked List FIFOs (buffering by destination bank)
    // -------------------------------------------------------------------------
    wire [PORTS-1:0]            lf_empty_check;
    reg  [PORTS-1:0]            linked_fifo_pop [0:3];
    reg  [PORTS_ADDR_WIDTH-1:0] request_routing       [0:PORTS-1];
    reg  [PORTS_ADDR_WIDTH-1:0] request_routing_check [0:PORTS-1];
    wire [LL_DATA_WIDTH-1:0]    send_buffer_stage_data [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : generate_buffer
            linked_list_fifo #(
                .WIDTH(LL_DATA_WIDTH),
                .DEPTH(FIFO_DEPTH),
                .FIFOS(PORTS),
                .GEN_COUNTERS(0),
                .GEN_EMPTY_CHECK(1),
                .GEN_OVERFLOW_PROTECTION(0),
                .GEN_UNDERFLOW_PROTECTION(0)
            ) lf (
                .rst(r_rst),
                .clk(clk),
                .push(send_reorder_valid[g]),
                .push_fifo(send_reorder_addr_low[g]),
                .pop(linked_fifo_pop[0][g]),
                .pop_fifo(request_routing[g]),
                .d({send_reorder_data[g], send_reorder_addr_high[g], send_reorder_write[g]}),
                .q(send_buffer_stage_data[g]),
                /* verilator lint_off PINCONNECTEMPTY */
                .empty(),
                .full(linked_fifo_full[g]),
                .count(),
                .almost_full(linked_fifo_almost_full[g]),
                .free_count(),
                /* verilator lint_on PINCONNECTEMPTY */
                .empty_check_fifo(request_routing_check[g]),
                .empty_check2(lf_empty_check[g])
            );
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Synchronized Omega Network Control Schedule
    // -------------------------------------------------------------------------
    reg [PORTS_ADDR_WIDTH-1:0] rr_counter;
    reg [PORTS_ADDR_WIDTH-1:0] rr_counter_fat [0:PORTS-1];
    reg [PORTS_ADDR_WIDTH-1:0] counter_pipeline [0:PIPE_DEPTH];

    initial begin
        rr_counter = {PORTS_ADDR_WIDTH{1'b0}};
        for (i = 0; i < PORTS; i = i + 1) begin
            rr_counter_fat[i]        = {PORTS_ADDR_WIDTH{1'b0}};
            request_routing_check[i] = {PORTS_ADDR_WIDTH{1'b0}};
            request_routing[i]       = {PORTS_ADDR_WIDTH{1'b0}};
        end
        for (i = 0; i <= PIPE_DEPTH; i = i + 1) begin
            counter_pipeline[i] = {PORTS_ADDR_WIDTH{1'b0}};
        end
        linked_fifo_pop[0] = {PORTS{1'b0}};
        linked_fifo_pop[1] = {PORTS{1'b0}};
        linked_fifo_pop[2] = {PORTS{1'b0}};
        linked_fifo_pop[3] = {PORTS{1'b0}};
    end

    always @(posedge clk) begin
        if (r_rst) begin
            rr_counter <= {PORTS_ADDR_WIDTH{1'b0}};
            for (i = 0; i < PORTS; i = i + 1) begin
                rr_counter_fat[i]        <= {PORTS_ADDR_WIDTH{1'b0}};
                request_routing_check[i] <= {PORTS_ADDR_WIDTH{1'b0}};
                request_routing[i]       <= {PORTS_ADDR_WIDTH{1'b0}};
            end
            for (i = 0; i <= PIPE_DEPTH; i = i + 1) begin
                counter_pipeline[i] <= {PORTS_ADDR_WIDTH{1'b0}};
            end
            linked_fifo_pop[0] <= {PORTS{1'b0}};
            linked_fifo_pop[1] <= {PORTS{1'b0}};
            linked_fifo_pop[2] <= {PORTS{1'b0}};
            linked_fifo_pop[3] <= {PORTS{1'b0}};
        end else begin
            rr_counter <= rr_counter + 1'b1;
            counter_pipeline[0] <= rr_counter;
            for (i = 0; i < PIPE_DEPTH; i = i + 1) begin
                counter_pipeline[i+1] <= counter_pipeline[i];
            end
            for (i = 0; i < PORTS; i = i + 1) begin
                rr_counter_fat[i]        <= rr_counter_fat[i] + 1'b1;
                request_routing_check[i] <= i[PORTS_ADDR_WIDTH-1:0] ^ rr_counter_fat[i];
                request_routing[i]       <= request_routing_check[i];
            end
            linked_fifo_pop[0] <= ~lf_empty_check;
            linked_fifo_pop[1] <= linked_fifo_pop[0];
            linked_fifo_pop[2] <= linked_fifo_pop[1];
            linked_fifo_pop[3] <= linked_fifo_pop[2];
        end
    end

    // -------------------------------------------------------------------------
    // Request Omega Network (Ports -> Memory Banks)
    // -------------------------------------------------------------------------
    wire [PORTS*LL_DATA_WIDTH-1:0] send_buffer_stage_data_1d;
    reg  [PORTS*LL_DATA_WIDTH-1:0] send_buffer_stage_data_1d_r [0:1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : gen_pack_req
            assign send_buffer_stage_data_1d[g*LL_DATA_WIDTH +: LL_DATA_WIDTH] = send_buffer_stage_data[g];
        end
    endgenerate

    always @(posedge clk) begin
        if (r_rst) begin
            send_buffer_stage_data_1d_r[0] <= {(PORTS*LL_DATA_WIDTH){1'b0}};
            send_buffer_stage_data_1d_r[1] <= {(PORTS*LL_DATA_WIDTH){1'b0}};
        end else begin
            send_buffer_stage_data_1d_r[0] <= send_buffer_stage_data_1d;
            send_buffer_stage_data_1d_r[1] <= send_buffer_stage_data_1d_r[0];
        end
    end

    reg [PORTS_ADDR_WIDTH-1:0] request_min_control;
    always @* begin
        for (i = 0; i < PORTS_ADDR_WIDTH; i = i + 1) begin
            request_min_control[PORTS_ADDR_WIDTH-1-i] =
                counter_pipeline[COUNTER_LL_STAGES + SEND_MIN_STAGES + 1 + 2*i][PORTS_ADDR_WIDTH-1-i];
        end
    end

    wire [PORTS*LL_DATA_WIDTH-1:0] send_min_stage_data_1d;
    wire [PORTS-1:0]               request_min_valid;

    omega_network_ff #(
        .WIDTH(LL_DATA_WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS)
    ) request_min (
        .clk(clk),
        .push(linked_fifo_pop[3]),
        .d_in(send_buffer_stage_data_1d_r[1]),
        .valid(request_min_valid),
        .d_out(send_min_stage_data_1d),
        .control(request_min_control)
    );

    wire [PORTS-1:0]           send_min_stage_write;
    wire [BANK_ADDR_WIDTH-1:0] send_min_stage_addr [0:PORTS-1];
    wire [REQ_DATA_WIDTH-1:0]  send_min_stage_data [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : gen_unpack_req
            localparam integer BASE = g * LL_DATA_WIDTH;
            assign send_min_stage_write[g] = send_min_stage_data_1d[BASE];
            assign send_min_stage_addr[g]  = send_min_stage_data_1d[BASE + 1 +: BANK_ADDR_WIDTH];
            assign send_min_stage_data[g]  = send_min_stage_data_1d[BASE + 1 + BANK_ADDR_WIDTH +: REQ_DATA_WIDTH];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Interleaved Single-Port Memory Banks
    // -------------------------------------------------------------------------
    wire [WIDTH-1:0]        recv_memory_stage_data    [0:PORTS-1];
    reg  [PORTS-1:0]        recv_memory_stage_valid;
    reg  [REORDER_BITS-1:0] recv_memory_stage_reorder [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : banks
            simple_ram #(
                .WIDTH(WIDTH),
                .DEPTH(FRAGMENT_DEPTH)
            ) bank (
                .clk(clk),
                .wr_en(send_min_stage_write[g] && request_min_valid[g]),
                .d(send_min_stage_data[g][WIDTH-1:0]),
                .addr(send_min_stage_addr[g]),
                .q(recv_memory_stage_data[g])
            );
        end
    endgenerate

    always @(posedge clk) begin
        if (r_rst) begin
            recv_memory_stage_valid <= {PORTS{1'b0}};
            for (i = 0; i < PORTS; i = i + 1) begin
                recv_memory_stage_reorder[i] <= {REORDER_BITS{1'b0}};
            end
        end else begin
            recv_memory_stage_valid <= request_min_valid & ~send_min_stage_write;
            for (i = 0; i < PORTS; i = i + 1) begin
                recv_memory_stage_reorder[i] <= send_min_stage_data[i][REORDER_BITS-1:0];
            end
        end
    end

    // -------------------------------------------------------------------------
    // Response Omega Network (Memory Banks -> Ports)
    // -------------------------------------------------------------------------
    wire [PORTS*(WIDTH+REORDER_BITS)-1:0] recv_memory_stage_1d;
    wire [PORTS*(WIDTH+REORDER_BITS)-1:0] recv_min_stage_data_1d;

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : memory_stage
            assign recv_memory_stage_1d[g*(WIDTH+REORDER_BITS) +: (WIDTH+REORDER_BITS)] =
                {recv_memory_stage_data[g], recv_memory_stage_reorder[g]};
            assign recv_min_stage_data[g] =
                recv_min_stage_data_1d[g*(WIDTH+REORDER_BITS) +: (WIDTH+REORDER_BITS)];
        end
    endgenerate

    reg [PORTS_ADDR_WIDTH-1:0] recv_min_control;
    always @* begin
        for (i = 0; i < PORTS_ADDR_WIDTH; i = i + 1) begin
            recv_min_control[PORTS_ADDR_WIDTH-1-i] =
                counter_pipeline[COUNTER_LL_STAGES + SEND_MIN_STAGES + 2 + 2*PORTS_ADDR_WIDTH + 2*i][PORTS_ADDR_WIDTH-1-i];
        end
    end

    omega_network_ff #(
        .WIDTH(WIDTH + REORDER_BITS),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS)
    ) response_min (
        .clk(clk),
        .push(recv_memory_stage_valid),
        .d_in(recv_memory_stage_1d),
        .valid(recv_min_stage_valid),
        .d_out(recv_min_stage_data_1d),
        .control(recv_min_control)
    );

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!r_rst) begin
            for (i = 0; i < PORTS; i = i + 1) begin
                if (linked_fifo_full[i] && send_reorder_valid[i]) begin
                    $display("ERROR: %0t %m linked_list_fifo overflow on port %0d", $time, i);
                    $fatal(1);
                end
                if (full[i] && (rd_en[i] || wr_en[i])) begin
                    $display("ERROR: %0t %m request issued while full on port %0d", $time, i);
                    $fatal(1);
                end
            end
        end
    end
`endif

endmodule
