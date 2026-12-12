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
    parameter PORTS          = 8,
    parameter WIDTH          = 64,
    parameter FRAGMENT_DEPTH = 512,
    parameter REORDER_DEPTH  = 32,
    parameter FIFO_DEPTH     = 32,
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

    localparam PORTS_ADDR_WIDTH = $clog2(PORTS);
    localparam BANK_ADDR_WIDTH  = ADDR_WIDTH - PORTS_ADDR_WIDTH;
    localparam REORDER_BITS     = $clog2(REORDER_DEPTH) + 1;
    localparam REQ_META_BITS    = REORDER_BITS + PORTS_ADDR_WIDTH;
    localparam REQ_DATA_WIDTH   = (WIDTH > REQ_META_BITS) ? WIDTH : REQ_META_BITS;
    localparam SEND_CB_WIDTH    = 1 + ADDR_WIDTH + REQ_DATA_WIDTH;
    localparam RECV_CB_WIDTH    = WIDTH + REORDER_BITS + PORTS_ADDR_WIDTH;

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
        if ((FIFO_DEPTH < 8) || ((FIFO_DEPTH & (FIFO_DEPTH - 1)) != 0)) begin
            $display("ERROR: %m FIFO_DEPTH (%0d) must be a power of 2 >= 8", FIFO_DEPTH);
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
    wire [PORTS-1:0] send_cross_bar_full;
    wire [PORTS-1:0] send_cross_bar_almost_full;
    wire [PORTS-1:0] recv_cross_bar_full;
    wire [PORTS-1:0] recv_cross_bar_almost_full;

    assign full = reorder_full | send_cross_bar_almost_full;

    // -------------------------------------------------------------------------
    // Reorder Queues & Input Request Registration
    // -------------------------------------------------------------------------
    reg  [PORTS-1:0]            send_reorder_valid;
    reg  [PORTS-1:0]            send_reorder_write;
    reg  [PORTS_ADDR_WIDTH-1:0] send_reorder_addr_low  [0:PORTS-1];
    reg  [BANK_ADDR_WIDTH-1:0]  send_reorder_addr_high [0:PORTS-1];
    reg  [REQ_DATA_WIDTH-1:0]   send_reorder_data      [0:PORTS-1];

    wire [REORDER_BITS-1:0]        index_tag               [0:PORTS-1];
    wire [PORTS-1:0]               recv_cross_bar_valid;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [PORTS*RECV_CB_WIDTH-1:0] recv_cross_bar_q_1d;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [WIDTH+REORDER_BITS-1:0]  recv_cross_bar_payload  [0:PORTS-1];
    wire [WIDTH+REORDER_BITS-1:0] recv_reorder_stage_data [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : generate_reorder
            assign recv_cross_bar_payload[g] =
                recv_cross_bar_q_1d[g*RECV_CB_WIDTH + PORTS_ADDR_WIDTH +: (WIDTH + REORDER_BITS)];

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
                .wr_en(recv_cross_bar_valid[g]),
                .d(recv_cross_bar_payload[g]),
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
                    send_reorder_data[i][REQ_META_BITS-1:0] <= {index_tag[i], i[PORTS_ADDR_WIDTH-1:0]};
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Request Fully-Connected Crossbar (Ports -> Memory Banks)
    // -------------------------------------------------------------------------
    wire [PORTS*SEND_CB_WIDTH-1:0] send_reorder_stage_data_1d;
    wire [PORTS-1:0]               send_cross_bar_valid;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [PORTS*SEND_CB_WIDTH-1:0] send_cross_bar_q_1d;
    /* verilator lint_on UNUSEDSIGNAL */

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : gen_pack_send_cb
            assign send_reorder_stage_data_1d[g*SEND_CB_WIDTH +: SEND_CB_WIDTH] =
                {send_reorder_data[g], send_reorder_addr_high[g], send_reorder_addr_low[g], send_reorder_write[g]};
        end
    endgenerate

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
        .d(send_reorder_stage_data_1d),
        .full(send_cross_bar_full),
        .valid(send_cross_bar_valid),
        .q(send_cross_bar_q_1d),
        .stall(recv_cross_bar_almost_full),
        .almost_full(send_cross_bar_almost_full)
    );

    wire [PORTS-1:0]           send_cb_write;
    wire [BANK_ADDR_WIDTH-1:0] send_cb_addr_high [0:PORTS-1];
    wire [REQ_DATA_WIDTH-1:0]  send_cb_data      [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : gen_unpack_send_cb
            localparam integer BASE = g * SEND_CB_WIDTH;
            assign send_cb_write[g]     = send_cross_bar_q_1d[BASE];
            assign send_cb_addr_high[g] = send_cross_bar_q_1d[BASE + 1 + PORTS_ADDR_WIDTH +: BANK_ADDR_WIDTH];
            assign send_cb_data[g]      = send_cross_bar_q_1d[BASE + 1 + ADDR_WIDTH +: REQ_DATA_WIDTH];
        end
    endgenerate

    // -------------------------------------------------------------------------
    // Interleaved Single-Port Memory Banks
    // -------------------------------------------------------------------------
    wire [WIDTH-1:0]         recv_memory_data  [0:PORTS-1];
    reg  [PORTS-1:0]         recv_memory_valid;
    reg  [REQ_META_BITS-1:0] recv_memory_meta  [0:PORTS-1];

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : generate_memory_fragment
            simple_ram #(
                .WIDTH(WIDTH),
                .DEPTH(FRAGMENT_DEPTH)
            ) scratch_memory_fragment (
                .clk(clk),
                .wr_en(send_cross_bar_valid[g] && send_cb_write[g]),
                .d(send_cb_data[g][WIDTH-1:0]),
                .addr(send_cb_addr_high[g]),
                .q(recv_memory_data[g])
            );
        end
    endgenerate

    always @(posedge clk) begin
        if (r_rst) begin
            recv_memory_valid <= {PORTS{1'b0}};
            for (i = 0; i < PORTS; i = i + 1) begin
                recv_memory_meta[i] <= {REQ_META_BITS{1'b0}};
            end
        end else begin
            for (i = 0; i < PORTS; i = i + 1) begin
                recv_memory_valid[i] <= send_cross_bar_valid[i] && !send_cb_write[i];
                recv_memory_meta[i]  <= send_cb_data[i][REQ_META_BITS-1:0];
            end
        end
    end

    // -------------------------------------------------------------------------
    // Response Fully-Connected Crossbar (Memory Banks -> Ports)
    // -------------------------------------------------------------------------
    wire [PORTS*RECV_CB_WIDTH-1:0] recv_memory_stage_data_1d;

    generate
        for (g = 0; g < PORTS; g = g + 1) begin : gen_pack_recv_cb
            assign recv_memory_stage_data_1d[g*RECV_CB_WIDTH +: RECV_CB_WIDTH] =
                {recv_memory_data[g], recv_memory_meta[g]};
        end
    endgenerate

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
        .d(recv_memory_stage_data_1d),
        .full(recv_cross_bar_full),
        .valid(recv_cross_bar_valid),
        .q(recv_cross_bar_q_1d),
        .stall({PORTS{1'b0}}),
        .almost_full(recv_cross_bar_almost_full)
    );

`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!r_rst) begin
            for (i = 0; i < PORTS; i = i + 1) begin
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
