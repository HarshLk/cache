`timescale 1ns/1ps

module tb_hamming_encoder;

    localparam integer RANDOM_TESTS = 256;

    reg  [31:0] data_in;
    wire [38:0] codeword_out;

    integer seed;
    integer rng_seed;
    integer random_seed_result;
    integer test_count;
    integer index;
    string  wave_path;

    hamming_encoder dut (
        .data_in      (data_in),
        .codeword_out (codeword_out)
    );

    function automatic bit is_parity_position(input integer position);
        begin
            is_parity_position =
                (position == 1)  ||
                (position == 2)  ||
                (position == 4)  ||
                (position == 8)  ||
                (position == 16) ||
                (position == 32);
        end
    endfunction

    function automatic [38:0] reference_encode(input [31:0] data);
        reg [38:0] expected;
        reg        parity_value;
        integer    position;
        integer    data_index;
        integer    parity_index;
        begin
            expected = 39'b0;
            data_index = 0;

            for (position = 1; position <= 38; position = position + 1) begin
                if (!is_parity_position(position)) begin
                    expected[position - 1] = data[data_index];
                    data_index = data_index + 1;
                end
            end

            for (parity_index = 0;
                 parity_index < 6;
                 parity_index = parity_index + 1) begin
                parity_value = 1'b0;

                for (position = 1;
                     position <= 38;
                     position = position + 1) begin
                    if ((position & (1 << parity_index)) != 0)
                        parity_value =
                            parity_value ^ expected[position - 1];
                end

                expected[(1 << parity_index) - 1] = parity_value;
            end

            expected[38] = ^expected[37:0];
            reference_encode = expected;
        end
    endfunction

    task automatic check_vector(input [31:0] test_data);
        reg [38:0] expected;
        reg [31:0] extracted_data;
        reg        group_parity;
        integer    position;
        integer    data_index;
        integer    parity_index;
        begin
            data_in = test_data;
            #1;

            expected = reference_encode(test_data);

            if (codeword_out !== expected) begin
                $fatal(
                    1,
                    "Encoder mismatch data=%08h expected=%010h actual=%010h",
                    test_data,
                    expected,
                    codeword_out
                );
            end

            extracted_data = 32'b0;
            data_index = 0;

            for (position = 1; position <= 38; position = position + 1) begin
                if (!is_parity_position(position)) begin
                    extracted_data[data_index] = codeword_out[position - 1];
                    data_index = data_index + 1;
                end
            end

            if (extracted_data !== test_data) begin
                $fatal(
                    1,
                    "Data placement mismatch input=%08h extracted=%08h",
                    test_data,
                    extracted_data
                );
            end

            for (parity_index = 0;
                 parity_index < 6;
                 parity_index = parity_index + 1) begin
                group_parity = 1'b0;

                for (position = 1;
                     position <= 38;
                     position = position + 1) begin
                    if ((position & (1 << parity_index)) != 0)
                        group_parity =
                            group_parity ^ codeword_out[position - 1];
                end

                if (group_parity !== 1'b0) begin
                    $fatal(
                        1,
                        "Parity group %0d is odd for data=%08h codeword=%010h",
                        parity_index,
                        test_data,
                        codeword_out
                    );
                end
            end

            if ((^codeword_out) !== 1'b0) begin
                $fatal(
                    1,
                    "Overall parity is odd for data=%08h codeword=%010h",
                    test_data,
                    codeword_out
                );
            end

            test_count = test_count + 1;
        end
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed))
            seed = 1;

        if ($value$plusargs("VCD=%s", wave_path)) begin
            $dumpfile(wave_path);
            $dumpvars(0, tb_hamming_encoder);
        end

        rng_seed = seed;
        random_seed_result = $urandom(rng_seed);
        test_count = 0;
        data_in = 32'b0;

        $display("tb_hamming_encoder: seed=%0d", seed);

        check_vector(32'h0000_0000);
        check_vector(32'hffff_ffff);
        check_vector(32'haaaa_aaaa);
        check_vector(32'h5555_5555);

        for (index = 0; index < 32; index = index + 1)
            check_vector(32'b1 << index);

        for (index = 0; index < 32; index = index + 1)
            check_vector(~(32'b1 << index));

        for (index = 0; index < RANDOM_TESTS; index = index + 1)
            check_vector($urandom);

        $display(
            "TEST_PASS tb_hamming_encoder vectors=%0d seed=%0d",
            test_count,
            seed
        );
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "tb_hamming_encoder timed out");
    end

endmodule
