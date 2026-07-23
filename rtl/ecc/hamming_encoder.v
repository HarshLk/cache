`timescale 1ns/1ps

module hamming_encoder (
    input  wire [31:0] data_in,
    output wire [38:0] codeword_out
);

    reg [38:0] encoded;
    reg        parity_value;
    integer    position;
    integer    data_index;
    integer    parity_index;

    always @(*) begin
        encoded = 39'b0;
        data_index = 0;

        for (position = 1; position <= 38; position = position + 1) begin
            if ((position != 1)  &&
                (position != 2)  &&
                (position != 4)  &&
                (position != 8)  &&
                (position != 16) &&
                (position != 32)) begin
                encoded[position - 1] = data_in[data_index];
                data_index = data_index + 1;
            end
        end

        for (parity_index = 0;
             parity_index < 6;
             parity_index = parity_index + 1) begin
            parity_value = 1'b0;

            for (position = 1; position <= 38; position = position + 1) begin
                if ((position & (1 << parity_index)) != 0)
                    parity_value = parity_value ^ encoded[position - 1];
            end

            encoded[(1 << parity_index) - 1] = parity_value;
        end

        encoded[38] = ^encoded[37:0];
    end

    assign codeword_out = encoded;

endmodule

