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

module reorder_queue_tb;
    localparam DEPTH            = 16;
    localparam ADDR_DEPTH_WIDTH = $clog2(DEPTH);
    localparam TAG_BITS         = ADDR_DEPTH_WIDTH + 1;
    localparam PAYLOAD_BITS     = 16;
    localparam WIDTH            = PAYLOAD_BITS + TAG_BITS;

    reg                 rst;
    reg                 clk;
    reg                 increment;
    wire [TAG_BITS-1:0] index_tag;
    wire                full;
    reg                 wr_en;
    reg  [WIDTH-1:0]    d;
    wire [WIDTH-1:0]    q;
    wire                valid;
    reg                 stall;

    reorder_queue #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .D_INDEX_LOCATION(0)
    ) dut (
        .rst(rst),
        .clk(clk),
        .increment(increment),
        .index_tag(index_tag),
        .full(full),
        .wr_en(wr_en),
        .d(d),
        .q(q),
        .valid(valid),
        .stall(stall)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    reg [TAG_BITS-1:0]     issued_tags [0:DEPTH-1];
    reg [PAYLOAD_BITS-1:0] issued_vals [0:DEPTH-1];
    integer out_idx;
    integer i;

    always @(posedge clk) begin
        if (!rst && valid) begin
            if (q[TAG_BITS +: PAYLOAD_BITS] !== issued_vals[out_idx]) begin
                $display("ERROR: out_idx=%0d got=%0h exp=%0h", out_idx, q[TAG_BITS +: PAYLOAD_BITS], issued_vals[out_idx]);
                $fatal(1);
            end
            out_idx = out_idx + 1;
        end
    end

    initial begin
        #100000;
        $display("ERROR: reorder_queue_tb watchdog timeout");
        $fatal(1);
    end

    initial begin
        rst       = 1'b1;
        increment = 1'b0;
        wr_en     = 1'b0;
        d         = 0;
        stall     = 1'b0;
        out_idx   = 0;

        repeat (3) @(negedge clk);
        if (!full) begin
            $display("ERROR: reorder_queue should assert full during reset");
            $fatal(1);
        end
        rst = 1'b0;
        while (full) @(negedge clk);

        // Issue DEPTH requests (should fill queue)
        for (i = 0; i < DEPTH; i = i + 1) begin
            if (full) begin
                $display("ERROR: premature full at i=%0d", i);
                $fatal(1);
            end
            issued_tags[i] = index_tag;
            issued_vals[i] = 16'hB000 + i[15:0];
            increment = 1'b1;
            @(negedge clk);
        end
        increment = 1'b0;
        if (!full) begin
            $display("ERROR: expected full after %0d increments", DEPTH);
            $fatal(1);
        end

        // Return responses completely in reverse order
        for (i = DEPTH - 1; i >= 0; i = i - 1) begin
            wr_en = 1'b1;
            d     = {issued_vals[i], issued_tags[i]};
            @(negedge clk);
        end
        wr_en = 1'b0;

        // Verify stall freezes draining
        stall = 1'b1;
        repeat (5) @(negedge clk);
        stall = 1'b0;

        repeat (DEPTH + 10) @(negedge clk);
        if (out_idx != DEPTH) begin
            $display("ERROR: expected %0d reordered outputs, got %0d", DEPTH, out_idx);
            $fatal(1);
        end

        // Test mid-run reset
        rst = 1'b1;
        repeat (2) @(negedge clk);
        rst = 1'b0;
        while (full) @(negedge clk);

        out_idx = 0;
        for (i = 0; i < 4; i = i + 1) begin
            issued_tags[i] = index_tag;
            issued_vals[i] = 16'hC000 + i[15:0];
            increment = 1'b1;
            @(negedge clk);
        end
        increment = 1'b0;
        for (i = 3; i >= 0; i = i - 1) begin
            wr_en = 1'b1;
            d     = {issued_vals[i], issued_tags[i]};
            @(negedge clk);
        end
        wr_en = 1'b0;
        repeat (16) @(negedge clk);

        if (out_idx != 4) begin
            $display("ERROR: post-reset reorder expected 4 outputs, got %0d", out_idx);
            $fatal(1);
        end

        $display("PASS: reorder_queue_tb");
        $finish;
    end

endmodule
