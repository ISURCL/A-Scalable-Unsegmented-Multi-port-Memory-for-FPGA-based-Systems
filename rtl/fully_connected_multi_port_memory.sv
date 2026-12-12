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

module fully_connected_multi_port_memory #(
    parameter int PORTS          = 8,
    parameter int WIDTH          = 64,
    parameter int FRAGMENT_DEPTH = 512,
    parameter int REORDER_DEPTH  = 32,
    parameter int FIFO_DEPTH     = 32,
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

    localparam int PORTS_ADDR_WIDTH = $clog2(PORTS);
    localparam int BANK_ADDR_WIDTH  = ADDR_WIDTH - PORTS_ADDR_WIDTH;
    localparam int REORDER_BITS     = $clog2(REORDER_DEPTH) + 1;
    localparam int REQ_META_BITS    = REORDER_BITS + PORTS_ADDR_WIDTH;
    localparam int REQ_DATA_WIDTH   = (WIDTH > REQ_META_BITS) ? WIDTH : REQ_META_BITS;
    localparam int SEND_CB_WIDTH    = 1 + ADDR_WIDTH + REQ_DATA_WIDTH;
    localparam int RECV_CB_WIDTH    = WIDTH + REORDER_BITS + PORTS_ADDR_WIDTH;
    localparam int RQ_WIDTH         = WIDTH + REORDER_BITS;

    typedef struct packed {
        logic [REQ_DATA_WIDTH-1:0]   data;
        logic [BANK_ADDR_WIDTH-1:0]  addr_high;
        logic [PORTS_ADDR_WIDTH-1:0] bank_id;
        logic                        wr_en;
    } send_pkt_t;

    typedef struct packed {
        logic [WIDTH-1:0]            data;
        logic [REORDER_BITS-1:0]     tag;
        logic [PORTS_ADDR_WIDTH-1:0] src_port;
    } recv_pkt_t;

    // Elaboration-time parameter validation
    if ((PORTS < 2) || ((PORTS & (PORTS - 1)) != 0)) begin : chk_ports
        $error("fully_connected_multi_port_memory: PORTS (%0d) must be a power of 2 >= 2", PORTS);
    end
    if ((FRAGMENT_DEPTH < 2) || ((FRAGMENT_DEPTH & (FRAGMENT_DEPTH - 1)) != 0)) begin : chk_frag
        $error("fully_connected_multi_port_memory: FRAGMENT_DEPTH (%0d) must be a power of 2 >= 2", FRAGMENT_DEPTH);
    end
    if ((REORDER_DEPTH < 4) || ((REORDER_DEPTH & (REORDER_DEPTH - 1)) != 0)) begin : chk_reorder
        $error("fully_connected_multi_port_memory: REORDER_DEPTH (%0d) must be a power of 2 >= 4", REORDER_DEPTH);
    end
    if ((FIFO_DEPTH < 8) || ((FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0)) begin : chk_fifo
        $error("fully_connected_multi_port_memory: FIFO_DEPTH (%0d) must be a power of 2 >= 8", FIFO_DEPTH);
    end

    logic r_rst;
    always_ff @(posedge clk) begin
        r_rst <= rst;
    end

    logic [PORTS-1:0] reorder_full;
    logic [PORTS-1:0] send_cross_bar_full;
    logic [PORTS-1:0] send_cross_bar_almost_full;
    logic [PORTS-1:0] recv_cross_bar_full;
    logic [PORTS-1:0] recv_cross_bar_almost_full;

    assign full = reorder_full | send_cross_bar_almost_full;

    // -------------------------------------------------------------------------
    // Reorder Queues & Input Request Registration
    // -------------------------------------------------------------------------
    logic [PORTS-1:0]            send_reorder_valid;
    logic [PORTS-1:0]            send_reorder_write;
    logic [PORTS_ADDR_WIDTH-1:0] send_reorder_addr_low  [0:PORTS-1];
    logic [BANK_ADDR_WIDTH-1:0]  send_reorder_addr_high [0:PORTS-1];
    logic [REQ_DATA_WIDTH-1:0]   send_reorder_data      [0:PORTS-1];

    logic [REORDER_BITS-1:0]          index_tag               [0:PORTS-1];
    logic [PORTS-1:0]                 recv_cross_bar_valid;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [PORTS-1:0][RECV_CB_WIDTH-1:0] recv_cross_bar_q_bus;
    /* verilator lint_on UNUSEDSIGNAL */
    logic [RQ_WIDTH-1:0]              recv_reorder_stage_data [0:PORTS-1];

    for (genvar g = 0; g < PORTS; g++) begin : generate_reorder
        /* verilator lint_off UNUSEDSIGNAL */
        recv_pkt_t recv_pkt;
        /* verilator lint_on UNUSEDSIGNAL */
        assign recv_pkt = recv_cross_bar_q_bus[g];

        reorder_queue #(
            .WIDTH(RQ_WIDTH),
            .DEPTH(REORDER_DEPTH),
            .D_INDEX_LOCATION(0)
        ) rq (
            .rst(r_rst),
            .clk(clk),
            .increment(rd_en[g] && !r_rst),
            .index_tag(index_tag[g]),
            .full(reorder_full[g]),
            .wr_en(recv_cross_bar_valid[g]),
            .d({recv_pkt.data, recv_pkt.tag}),
            .q(recv_reorder_stage_data[g]),
            .valid(valid[g]),
            .stall(stall[g])
        );

        assign q[g] = recv_reorder_stage_data[g][REORDER_BITS +: WIDTH];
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
                    send_reorder_data[i][REQ_META_BITS-1:0] <= {index_tag[i], i[PORTS_ADDR_WIDTH-1:0]};
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Request Fully-Connected Crossbar (Ports -> Memory Banks)
    // -------------------------------------------------------------------------
    logic [PORTS-1:0][SEND_CB_WIDTH-1:0] send_reorder_stage_bus;
    logic [PORTS-1:0]                    send_cross_bar_valid;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [PORTS-1:0][SEND_CB_WIDTH-1:0] send_cross_bar_q_bus;
    /* verilator lint_on UNUSEDSIGNAL */

    for (genvar g = 0; g < PORTS; g++) begin : gen_pack_send_cb
        send_pkt_t pkt_in;

        always_comb begin
            pkt_in.data               = send_reorder_data[g];
            pkt_in.addr_high          = send_reorder_addr_high[g];
            pkt_in.bank_id            = send_reorder_addr_low[g];
            pkt_in.wr_en              = send_reorder_write[g];
            send_reorder_stage_bus[g] = pkt_in;
        end
    end

    cross_bar #(
        .WIDTH(SEND_CB_WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS),
        .FIFO_DEPTH(FIFO_DEPTH),
        .OUT_PORT_ADDR_LSB(1),
        .ALMOST_FULL_THRESHOLD(2)
    ) send_cross_bar (
        .rst(r_rst),
        .clk(clk),
        .wr_en(send_reorder_valid),
        .d(send_reorder_stage_bus),
        .full(send_cross_bar_full),
        .valid(send_cross_bar_valid),
        .q(send_cross_bar_q_bus),
        .stall(recv_cross_bar_almost_full),
        .almost_full(send_cross_bar_almost_full)
    );

    logic [PORTS-1:0]          send_cb_write;
    logic [REQ_DATA_WIDTH-1:0] send_cb_data [0:PORTS-1];

    // -------------------------------------------------------------------------
    // Interleaved Single-Port Memory Banks
    // -------------------------------------------------------------------------
    logic [WIDTH-1:0]         recv_memory_data  [0:PORTS-1];
    logic [PORTS-1:0]         recv_memory_valid;
    logic [REQ_META_BITS-1:0] recv_memory_meta  [0:PORTS-1];

    for (genvar g = 0; g < PORTS; g++) begin : generate_memory_fragment
        /* verilator lint_off UNUSEDSIGNAL */
        send_pkt_t pkt_out;
        /* verilator lint_on UNUSEDSIGNAL */
        assign pkt_out          = send_cross_bar_q_bus[g];
        assign send_cb_write[g] = pkt_out.wr_en;
        assign send_cb_data[g]  = pkt_out.data;

        simple_ram #(
            .WIDTH(WIDTH),
            .DEPTH(FRAGMENT_DEPTH)
        ) scratch_memory_fragment (
            .clk(clk),
            .wr_en(send_cross_bar_valid[g] && pkt_out.wr_en),
            .d(pkt_out.data[WIDTH-1:0]),
            .addr(pkt_out.addr_high),
            .q(recv_memory_data[g])
        );
    end

    always_ff @(posedge clk) begin
        if (r_rst) begin
            recv_memory_valid <= '0;
            for (int i = 0; i < PORTS; i++) begin
                recv_memory_meta[i] <= '0;
            end
        end else begin
            for (int i = 0; i < PORTS; i++) begin
                recv_memory_valid[i] <= send_cross_bar_valid[i] && !send_cb_write[i];
                recv_memory_meta[i]  <= send_cb_data[i][REQ_META_BITS-1:0];
            end
        end
    end

    // -------------------------------------------------------------------------
    // Response Fully-Connected Crossbar (Memory Banks -> Ports)
    // -------------------------------------------------------------------------
    logic [PORTS-1:0][RECV_CB_WIDTH-1:0] recv_memory_stage_bus;

    for (genvar g = 0; g < PORTS; g++) begin : gen_pack_recv_cb
        recv_pkt_t mem_resp;

        always_comb begin
            mem_resp.data            = recv_memory_data[g];
            mem_resp.tag             = recv_memory_meta[g][REQ_META_BITS-1:PORTS_ADDR_WIDTH];
            mem_resp.src_port        = recv_memory_meta[g][PORTS_ADDR_WIDTH-1:0];
            recv_memory_stage_bus[g] = mem_resp;
        end
    end

    cross_bar #(
        .WIDTH(RECV_CB_WIDTH),
        .IN_PORTS(PORTS),
        .OUT_PORTS(PORTS),
        .FIFO_DEPTH(FIFO_DEPTH),
        .OUT_PORT_ADDR_LSB(0),
        .ALMOST_FULL_THRESHOLD(4)
    ) recv_cross_bar (
        .rst(r_rst),
        .clk(clk),
        .wr_en(recv_memory_valid),
        .d(recv_memory_stage_bus),
        .full(recv_cross_bar_full),
        .valid(recv_cross_bar_valid),
        .q(recv_cross_bar_q_bus),
        .stall('0),
        .almost_full(recv_cross_bar_almost_full)
    );

`ifndef SYNTHESIS
    always_ff @(posedge clk) begin
        if (!r_rst) begin
            for (int i = 0; i < PORTS; i++) begin
                if (send_cross_bar_full[i] && send_reorder_valid[i]) begin
                    $display("ERROR: %0t %m send_cross_bar overflow on port %0d", $time, i);
                    $fatal(1);
                end
                if (recv_cross_bar_full[i] && recv_memory_valid[i]) begin
                    $display("ERROR: %0t %m recv_cross_bar overflow on bank %0d", $time, i);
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
