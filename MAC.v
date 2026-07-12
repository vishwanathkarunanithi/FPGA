// ==========================================
// TOP MODULE
// ==========================================
module mac(
    input wire clk,       
    input wire rxd,       
    output wire txd,      
    output wire [15:0] leds, // 16 LEDs
    output wire [7:0] disp1, // 7-Seg Digit 4 (Hex MSB)
    output wire [7:0] disp2, // 7-Seg Digit 3
    output wire [7:0] disp3, // 7-Seg Digit 2
    output wire [7:0] disp4  // 7-Seg Digit 1 (Hex LSB)
);

    wire [7:0] rx_data;
    wire rx_ready;
    reg tx_start = 0;
    reg [7:0] tx_data = 0;
    wire tx_busy;

    // Instantiate UART TX and RX modules
    uart_rx rx_inst(
        .clk(clk),
        .rx(rxd),
        .rx_data(rx_data),
        .rx_ready(rx_ready)
    );

    uart_tx tx_inst(
        .clk(clk),
        .tx_data(tx_data),
        .tx_start(tx_start),
        .tx(txd),
        .tx_busy(tx_busy)
    );

    // MAC Logic Registers
    reg [15:0] accumulator = 0;
    reg overflow = 0;
    reg [7:0] cmd = 0;
    reg [7:0] A_in = 0;
    reg [7:0] B_in = 0;

    // ----- OUTPUT ASSIGNMENTS -----
    assign leds = accumulator; // Show accumulator on 16 LEDs

    wire [6:0] seg1, seg2, seg3, seg4;
    
    // Decode the 16-bit accumulator into 4 hex digits for the displays
    hex_to_7seg h1(.hex(accumulator[15:12]), .seg(seg1));
    hex_to_7seg h2(.hex(accumulator[11:8]),  .seg(seg2));
    hex_to_7seg h3(.hex(accumulator[7:4]),   .seg(seg3));
    hex_to_7seg h4(.hex(accumulator[3:0]),   .seg(seg4));

    // Combine 7-segment data with decimal point (dp = 0)
    assign disp1 = {seg1, 1'b0};
    assign disp2 = {seg2, 1'b0};
    assign disp3 = {seg3, 1'b0};
    assign disp4 = {seg4, 1'b0};

    // ----- COMMUNICATION STATE MACHINE -----
    reg [3:0] state = 0;

    always @(posedge clk) begin
        tx_start <= 0; // Default off

        case (state)
            0: begin // Wait for Command Byte
                if (rx_ready) begin
                    cmd <= rx_data;
                    state <= 1;
                end
            end
            1: begin // Wait for Input A
                if (rx_ready) begin
                    A_in <= rx_data;
                    state <= 2;
                end
            end
            2: begin // Wait for Input B and Execute
                if (rx_ready) begin
                    B_in <= rx_data;
                    
                    if (cmd == 8'h02) begin
                        accumulator <= 0;
                        overflow <= 0;
                    end else if (cmd == 8'h01) begin
                        {overflow, accumulator} <= accumulator + (A_in[3:0] * rx_data[3:0]);
                    end
                    
                    state <= 3;
                end
            end
            3: begin // Transmit High Byte
                if (!tx_busy) begin
                    tx_data <= accumulator[15:8];
                    tx_start <= 1;
                    state <= 4;
                end
            end
            4: begin
                if (tx_busy) state <= 5;
            end
            5: begin // Transmit Low Byte
                if (!tx_busy) begin
                    tx_data <= accumulator[7:0];
                    tx_start <= 1;
                    state <= 6;
                end
            end
            6: begin
                if (tx_busy) state <= 7;
            end
            7: begin // Transmit Overflow Byte
                if (!tx_busy) begin
                    tx_data <= {7'b0, overflow};
                    tx_start <= 1;
                    state <= 8;
                end
            end
            8: begin
                if (tx_busy) state <= 9;
            end
            9: begin
                if (!tx_busy) state <= 0;
            end
        endcase
    end
endmodule

// ==========================================
// HELPER MODULE 1: Hex to 7-Segment Decoder
// ==========================================
module hex_to_7seg(
    input wire [3:0] hex,
    output reg [6:0] seg // {a, b, c, d, e, f, g}
);
    always @(*) begin
        case(hex)
            4'h0: seg = 7'b1111110;
            4'h1: seg = 7'b0110000;
            4'h2: seg = 7'b1101101;
            4'h3: seg = 7'b1111001;
            4'h4: seg = 7'b0110011;
            4'h5: seg = 7'b1011011;
            4'h6: seg = 7'b1011111;
            4'h7: seg = 7'b1110000;
            4'h8: seg = 7'b1111111;
            4'h9: seg = 7'b1111011;
            4'hA: seg = 7'b1110111;
            4'hB: seg = 7'b0011111;
            4'hC: seg = 7'b1001110;
            4'hD: seg = 7'b0111101;
            4'hE: seg = 7'b1001111;
            4'hF: seg = 7'b1000111;
            default: seg = 7'b0000000;
        endcase
    end
endmodule

// ==========================================
// HELPER MODULE 2: UART Receiver
// ==========================================
module uart_rx(
    input wire clk,
    input wire rx,
    output reg [7:0] rx_data = 0,
    output reg rx_ready = 0
);
    parameter CLKS_PER_BIT = 2083; // 20 MHz / 9600 baud
    reg [15:0] clk_count = 0;
    reg [3:0] bit_index = 0;
    reg [2:0] state = 0;

    reg rx1 = 1, rx2 = 1;
    always @(posedge clk) begin rx1 <= rx; rx2 <= rx1; end

    always @(posedge clk) begin
        rx_ready <= 0;
        case (state)
            0: begin
                if (rx2 == 0) begin clk_count <= 0; state <= 1; end
            end
            1: begin
                if (clk_count < (CLKS_PER_BIT / 2)) clk_count <= clk_count + 1;
                else begin
                    if (rx2 == 0) begin clk_count <= 0; bit_index <= 0; state <= 2; end
                    else state <= 0;
                end
            end
            2: begin
                if (clk_count < CLKS_PER_BIT - 1) clk_count <= clk_count + 1;
                else begin
                    clk_count <= 0;
                    rx_data[bit_index] <= rx2;
                    if (bit_index < 7) bit_index <= bit_index + 1;
                    else state <= 3;
                end
            end
            3: begin
                if (clk_count < CLKS_PER_BIT - 1) clk_count <= clk_count + 1;
                else begin rx_ready <= 1; state <= 0; end
            end
        endcase
    end
endmodule

// ==========================================
// HELPER MODULE 3: UART Transmitter
// ==========================================
module uart_tx(
    input wire clk,
    input wire [7:0] tx_data,
    input wire tx_start,
    output reg tx = 1,
    output reg tx_busy = 0
);
    parameter CLKS_PER_BIT = 2083; // 20 MHz / 9600 baud
    reg [15:0] clk_count = 0;
    reg [3:0] bit_index = 0;
    reg [7:0] tx_data_r = 0;
    reg [2:0] state = 0;

    always @(posedge clk) begin
        case (state)
            0: begin
                tx <= 1; tx_busy <= 0;
                if (tx_start) begin
                    tx_data_r <= tx_data; tx_busy <= 1; clk_count <= 0; state <= 1;
                end
            end
            1: begin
                tx <= 0;
                if (clk_count < CLKS_PER_BIT - 1) clk_count <= clk_count + 1;
                else begin clk_count <= 0; bit_index <= 0; state <= 2; end
            end
            2: begin
                tx <= tx_data_r[bit_index];
                if (clk_count < CLKS_PER_BIT - 1) clk_count <= clk_count + 1;
                else begin
                    clk_count <= 0;
                    if (bit_index < 7) bit_index <= bit_index + 1;
                    else state <= 3;
                end
            end
            3: begin
                tx <= 1;
                if (clk_count < CLKS_PER_BIT - 1) clk_count <= clk_count + 1;
                else state <= 0;
            end
        endcase
    end
endmodule
