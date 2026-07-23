`timescale 1ns/1ps

module hamming_decoder (
    input  wire [38:0] codeword_in,
    output wire [31:0] data_out,
    output wire [38:0] corrected_codeword,
    output wire        correctable_error,
    output wire        uncorrectable_error
);

    reg [31:0] decoded_data;
    reg [38:0] corrected;
    reg [5:0]  syndrome;
    reg        parity_value;
    reg        overall_mismatch;
    reg        correctable;
    reg        uncorrectable;
    integer    position;
    integer    data_index;
    integer    parity_index;

    always @(*) begin
        syndrome = 6'b0;

        for (parity_index = 0;
             parity_index < 6;
             parity_index = parity_index + 1) begin
            parity_value = 1'b0;

            for (position = 1; position <= 38; position = position + 1) begin
                if ((position & (1 << parity_index)) != 0)
                    parity_value =
                        parity_value ^ codeword_in[position - 1];
            end

            syndrome[parity_index] = parity_value;
        end

        overall_mismatch = ^codeword_in;
        corrected = codeword_in;
        correctable = 1'b0;
        uncorrectable = 1'b0;

        if (overall_mismatch) begin
            if (syndrome == 0) begin
                corrected[38] = ~codeword_in[38];
                correctable = 1'b1;
            end else if (syndrome <= 38) begin
                corrected[syndrome - 1] = ~codeword_in[syndrome - 1];
                correctable = 1'b1;
            end else begin
                uncorrectable = 1'b1;
            end
        end else if (syndrome != 0) begin
            uncorrectable = 1'b1;
        end

        decoded_data = 32'b0;
        data_index = 0;

        for (position = 1; position <= 38; position = position + 1) begin
            if ((position != 1)  &&
                (position != 2)  &&
                (position != 4)  &&
                (position != 8)  &&
                (position != 16) &&
                (position != 32)) begin
                decoded_data[data_index] = corrected[position - 1];
                data_index = data_index + 1;
            end
        end
    end

    assign data_out = decoded_data;
    assign corrected_codeword = corrected;
    assign correctable_error = correctable;
    assign uncorrectable_error = uncorrectable;

endmodule
