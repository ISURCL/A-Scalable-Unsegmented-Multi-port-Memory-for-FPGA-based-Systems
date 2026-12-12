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
    parameter int PORTS          = 8,
    parameter int WIDTH          = 64,
    parameter int FRAGMENT_DEPTH = 512,
    parameter int REORDER_DEPTH  = 32,
    parameter int FIFO_DEPTH     = REORDER_DEPTH,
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

    localparam int PORTS_ADDR_WIDTH  = $clog2(PORTS);
    localparam int BANK_ADDR_WIDTH   = ADDR_WIDTH - PORTS_ADDR_WIDTH;
    localparam int REORDER_BITS      = $clog2(REORDER_DEPTH) + 1;
    localparam int REQ_DATA_WIDTH    = (WIDTH > REORDER_BITS) ? WIDTH : REORDER_BITS;
    localparam int LL_DATA_WIDTH     = REQ_DATA_WIDTH + BANK_ADDR_WIDTH + 1;
    localparam int RESP_DATA_WIDTH   = WIDTH + REORDER_BITS;
    localparam int COUNTER_LL_STAGES = 1;
    localparam int SEND_MIN_STAGES   = 2;
    localparam int PIPE_DEPTH        = COUNTER_LL_STAGES + SEND_MIN_STAGES + 2 + 2 * PORTS_ADDR_WIDTH + 2 * (PORTS_ADDR_WIDTH - 1);

    typedef struct packed {
        logic [REQ_DATA_WIDTH-1:0]  data;
        logic [BANK_ADDR_WIDTH-1:0] addr;
        logic                       wr_en;
    } req_pkt_t;

    typedef struct packed {
        logic [WIDTH-1:0]        data;
        logic [REORDER_BITS-1:0] tag;
    } resp_pkt_t;

    // Elaboration-time parameter validation
    if ((PORTS < 2) || ((PORTS & (PORTS - 1)) != 0)) begin : chk_ports
        $error("omega_multi_port_memory: PORTS (%0d) must be a power of 2 >= 2", PORTS);
    end
    if ((FRAGMENT_DEPTH < 2) || ((FRAGMENT_DEPTH & (FRAGMENT_DEPTH - 1)) != 0)) begin : chk_frag
        $error("omega_multi_port_memory: FRAGMENT_DEPTH (%0d) must be a power of 2 >= 2", FRAGMENT_DEPTH);
    end
    if ((REORDER_DEPTH < 4) || ((REORDER_DEPTH & (REORDER_DEPTH - 1)) != 0)) begin : chk_reorder
        $error("omega_multi_port_memory: REORDER_DEPTH (%0d) must be a power of 2 >= 4", REORDER_DEPTH);
    end
    if ((FIFO_DEPTH <= PORTS) || ((FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0)) begin : chk_fifo
        $error("omega_multi_port_memory: FIFO_DEPTH (%0d) must be a power of 2 > PORTS (%0d)", FIFO_DEPTH, PORTS);
    end

    logic r_rst;
    always_ff @(posedge clk) begin
        r_rst <= rst;
    end

    logic [PORTS-1:0] reorder_full;
    logic [PORTS-1:0] linked_fifo_full;
    logic [PORTS-1:0] linked_fifo_almost_full;

    assign full = reorder_full | linked_fifo_almost_full;

    // -------------------------------------------------------------------------
    // Reorder Queues & Input Request Registration
    // -------------------------------------------------------------------------
    logic [PORTS-1:0]            send_reorder_valid;
    logic [PORTS-1:0]            send_reorder_write;
    logic [PORTS_ADDR_WIDTH-1:0] send_reorder_addr_low  [0:PORTS-1];
    logic [BANK_ADDR_WIDTH-1:0]  send_reorder_addr_high [0:PORTS-1];
    logic [REQ_DATA_WIDTH-1:0]   send_reorder_data      [0:PORTS-1];

    logic [REORDER_BITS-1:0]            index_tag               [0:PORTS-1];
    logic [PORTS-1:0][RESP_DATA_WIDTH-1:0] recv_min_stage_data;
    logic [PORTS-1:0]                   recv_min_stage_valid;
    logic [RESP_DATA_WIDTH-1:0]         recv_reorder_stage_data [0:PORTS-1];

    for (genvar g = 0; g < PORTS; g++) begin : generate_reorder
        /* verilator lint_off UNUSEDSIGNAL */
        resp_pkt_t rq_out;
        /* verilator lint_on UNUSEDSIGNAL */

        reorder_queue #(
            .WIDTH(RESP_DATA_WIDTH),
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

        assign rq_out = recv_reorder_stage_data[g];
        assign q[g]   = rq_out.data;
    end

    always_ff @(posedge clk) begin
        if (r_rst) begin
            send_reorder_valid <= '0;
            send_reorder_write <= '0;
            for (int i = 0; i < PORTS; i++) begin
                send_reorder_addr_low[i]  <= '0;
                send_reorder_addr_high[i] <= '0;
                send_reorder_data[i]      <= '0;
            end
        end else begin
            for (int i = 0; i < PORTS; i++) begin
                send_reorder_valid[i]     <= rd_en[i] || wr_en[i];
                send_reorder_write[i]     <= wr_en[i];
                send_reorder_addr_low[i]  <= addr[i][PORTS_ADDR_WIDTH-1:0];
                send_reorder_addr_high[i] <= addr[i][ADDR_WIDTH-1:PORTS_ADDR_WIDTH];
                send_reorder_data[i]      <= '0;
                if (wr_en[i]) begin
                    send_reorder_data[i][WIDTH-1:0] <= d[i];
                end else if (rd_en[i]) begin
                    send_reorder_data[i][REORDER_BITS-1:0] <= index_tag[i];
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Per-Port Linked List FIFOs (buffering by destination bank)
    // -------------------------------------------------------------------------
    logic [PORTS-1:0]                 lf_empty_check;
    logic [PORTS-1:0]                 linked_fifo_pop [0:3];
    logic [PORTS_ADDR_WIDTH-1:0]      request_routing       [0:PORTS-1];
    logic [PORTS_ADDR_WIDTH-1:0]      request_routing_check [0:PORTS-1];
    logic [PORTS-1:0][LL_DATA_WIDTH-1:0] send_buffer_stage_data;

    for (genvar g = 0; g < PORTS; g++) begin : generate_buffer
        req_pkt_t lf_in_pkt;

        always_comb begin
            lf_in_pkt.data  = send_reorder_data[g];
            lf_in_pkt.addr  = send_reorder_addr_high[g];
            lf_in_pkt.wr_en = send_reorder_write[g];
        end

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
            .d(lf_in_pkt),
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

    // -------------------------------------------------------------------------
    // Synchronized Omega Network Control Schedule
    // -------------------------------------------------------------------------
    logic [PORTS_ADDR_WIDTH-1:0] rr_counter;
    logic [PORTS_ADDR_WIDTH-1:0] rr_counter_fat [0:PORTS-1];
    logic [PORTS_ADDR_WIDTH-1:0] counter_pipeline [0:PIPE_DEPTH];

    initial begin
        rr_counter = '0;
        for (int i = 0; i < PORTS; i++) begin
            rr_counter_fat[i]        = '0;
            request_routing_check[i] = '0;
            request_routing[i]       = '0;
        end
        for (int i = 0; i <= PIPE_DEPTH; i++) begin
            counter_pipeline[i] = '0;
        end
        for (int i = 0; i < 4; i++) begin
            linked_fifo_pop[i] = '0;
        end
    end

    always_ff @(posedge clk) begin
        if (r_rst) begin
            rr_counter <= '0;
            for (int i = 0; i < PORTS; i++) begin
                rr_counter_fat[i]        <= '0;
                request_routing_check[i] <= '0;
                request_routing[i]       <= '0;
            end
            for (int i = 0; i <= PIPE_DEPTH; i++) begin
                counter_pipeline[i] <= '0;
            end
            for (int i = 0; i < 4; i++) begin
                linked_fifo_pop[i] <= '0;
            end
        end else begin
            rr_counter <= rr_counter + 1'b1;
            counter_pipeline[0] <= rr_counter;
            for (int i = 0; i < PIPE_DEPTH; i++) begin
                counter_pipeline[i+1] <= counter_pipeline[i];
            end
            for (int i = 0; i < PORTS; i++) begin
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
    logic [PORTS-1:0][LL_DATA_WIDTH-1:0] send_buffer_stage_data_r [0:1];

    always_ff @(posedge clk) begin
        if (r_rst) begin
            send_buffer_stage_data_r[0] <= '0;
            send_buffer_stage_data_r[1] <= '0;
        end else begin
            send_buffer_stage_data_r[0] <= send_buffer_stage_data;
            send_buffer_stage_data_r[1] <= send_buffer_stage_data_r[0];
        end
    end

    logic [PORTS_ADDR_WIDTH-1:0] request_min_control;
    always_comb begin
        for (int i = 0; i < PORTS_ADDR_WIDTH; i++) begin
            request_min_control[PORTS_ADDR_WIDTH-1-i] =
                counter_pipeline[COUNTER_LL_STAGES + SEND_MIN_STAGES + 1 + 2*i][PORTS_ADDR_WIDTH-1-i];
        end
    end

    logic [PORTS-1:0][LL_DATA_WIDTH-1:0] send_min_stage_data_bus;
    logic [PORTS-1:0]                    request_min_valid;

    omega_network_ff #(
        .WIDTH(LL_DATA_WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS)
    ) request_min (
        .clk(clk),
        .push(linked_fifo_pop[3]),
        .d_in(send_buffer_stage_data_r[1]),
        .valid(request_min_valid),
        .d_out(send_min_stage_data_bus),
        .control(request_min_control)
    );

    logic [PORTS-1:0]          send_min_stage_write;
    logic [REQ_DATA_WIDTH-1:0] send_min_stage_data [0:PORTS-1];

    // -------------------------------------------------------------------------
    // Interleaved Single-Port Memory Banks
    // -------------------------------------------------------------------------
    logic [WIDTH-1:0]        recv_memory_stage_data    [0:PORTS-1];
    logic [PORTS-1:0]        recv_memory_stage_valid;
    logic [REORDER_BITS-1:0] recv_memory_stage_reorder [0:PORTS-1];

    for (genvar g = 0; g < PORTS; g++) begin : banks
        req_pkt_t min_pkt;
        assign min_pkt                 = send_min_stage_data_bus[g];
        assign send_min_stage_write[g] = min_pkt.wr_en;
        assign send_min_stage_data[g]  = min_pkt.data;

        simple_ram #(
            .WIDTH(WIDTH),
            .DEPTH(FRAGMENT_DEPTH)
        ) bank (
            .clk(clk),
            .wr_en(min_pkt.wr_en && request_min_valid[g]),
            .d(min_pkt.data[WIDTH-1:0]),
            .addr(min_pkt.addr),
            .q(recv_memory_stage_data[g])
        );
    end

    always_ff @(posedge clk) begin
        if (r_rst) begin
            recv_memory_stage_valid <= '0;
            for (int i = 0; i < PORTS; i++) begin
                recv_memory_stage_reorder[i] <= '0;
            end
        end else begin
            recv_memory_stage_valid <= request_min_valid & ~send_min_stage_write;
            for (int i = 0; i < PORTS; i++) begin
                recv_memory_stage_reorder[i] <= send_min_stage_data[i][REORDER_BITS-1:0];
            end
        end
    end

    // -------------------------------------------------------------------------
    // Response Omega Network (Memory Banks -> Ports)
    // -------------------------------------------------------------------------
    logic [PORTS-1:0][RESP_DATA_WIDTH-1:0] recv_memory_stage_bus;

    for (genvar g = 0; g < PORTS; g++) begin : memory_stage
        resp_pkt_t mem_resp;

        always_comb begin
            mem_resp.data            = recv_memory_stage_data[g];
            mem_resp.tag             = recv_memory_stage_reorder[g];
            recv_memory_stage_bus[g] = mem_resp;
        end
    end

    logic [PORTS_ADDR_WIDTH-1:0] recv_min_control;
    always_comb begin
        for (int i = 0; i < PORTS_ADDR_WIDTH; i++) begin
            recv_min_control[PORTS_ADDR_WIDTH-1-i] =
                counter_pipeline[COUNTER_LL_STAGES + SEND_MIN_STAGES + 2 + 2*PORTS_ADDR_WIDTH + 2*i][PORTS_ADDR_WIDTH-1-i];
        end
    end

    omega_network_ff #(
        .WIDTH(RESP_DATA_WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS)
    ) response_min (
        .clk(clk),
        .push(recv_memory_stage_valid),
        .d_in(recv_memory_stage_bus),
        .valid(recv_min_stage_valid),
        .d_out(recv_min_stage_data),
        .control(recv_min_control)
    );

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (!r_rst) begin
            for (int i = 0; i < PORTS; i++) begin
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
