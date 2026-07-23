`timescale 1ns/1ps

module tb_hamming_decoder;

    localparam integer RANDOM_SINGLE_TESTS = 64;

    reg  [31:0] data_in;
    reg  [38:0] codeword_in;
    wire [38:0] encoded_codeword;
    wire [31:0] data_out;
    wire [38:0] corrected_codeword;
    wire        correctable_error;
    wire        uncorrectable_error;

    integer seed;
    integer rng_seed;
    integer random_seed_result;
    integer clean_count;
    integer single_count;
    integer double_count;
    integer index;
    string  wave_path;

    hamming_encoder encoder (
        .data_in      (data_in),
        .codeword_out (encoded_codeword)
    );

    hamming_decoder dut (
        .codeword_in         (codeword_in),
        .data_out            (data_out),
        .corrected_codeword  (corrected_codeword),
        .correctable_error   (correctable_error),
        .uncorrectable_error (uncorrectable_error)
    );

    task automatic check_error_flags_exclusive;
        begin
            if (correctable_error && uncorrectable_error) begin
                $fatal(
                    1,
                    "Error flags asserted together codeword=%010h",
                    codeword_in
                );
            end
        end
    endtask

    task automatic check_no_error(input [31:0] test_data);
        reg [38:0] original_codeword;
        begin
            data_in = test_data;
            #1;
            original_codeword = encoded_codeword;
            codeword_in = original_codeword;
            #1;

            check_error_flags_exclusive();

            if (correctable_error || uncorrectable_error) begin
                $fatal(
                    1,
                    "Clean codeword reported an error data=%08h codeword=%010h",
                    test_data,
                    original_codeword
                );
            end

            if (data_out !== test_data) begin
                $fatal(
                    1,
                    "Clean decode mismatch expected=%08h actual=%08h",
                    test_data,
                    data_out
                );
            end

            if (corrected_codeword !== original_codeword) begin
                $fatal(
                    1,
                    "Clean codeword changed expected=%010h actual=%010h",
                    original_codeword,
                    corrected_codeword
                );
            end

            clean_count = clean_count + 1;
        end
    endtask

    task automatic check_all_single_errors(input [31:0] test_data);
        reg [38:0] original_codeword;
        integer    bit_index;
        begin
            data_in = test_data;
            #1;
            original_codeword = encoded_codeword;

            for (bit_index = 0; bit_index < 39; bit_index = bit_index + 1) begin
                codeword_in = original_codeword ^ (39'b1 << bit_index);
                #1;

                check_error_flags_exclusive();

                if (!correctable_error || uncorrectable_error) begin
                    $fatal(
                        1,
                        "Single-bit error misclassified data=%08h bit=%0d codeword=%010h",
                        test_data,
                        bit_index,
                        codeword_in
                    );
                end

                if (data_out !== test_data) begin
                    $fatal(
                        1,
                        "Single-bit correction returned wrong data expected=%08h actual=%08h bit=%0d",
                        test_data,
                        data_out,
                        bit_index
                    );
                end

                if (corrected_codeword !== original_codeword) begin
                    $fatal(
                        1,
                        "Single-bit correction mismatch expected=%010h actual=%010h bit=%0d",
                        original_codeword,
                        corrected_codeword,
                        bit_index
                    );
                end

                single_count = single_count + 1;
            end
        end
    endtask

    task automatic check_all_double_errors(input [31:0] test_data);
        reg [38:0] original_codeword;
        integer    first_bit;
        integer    second_bit;
        begin
            data_in = test_data;
            #1;
            original_codeword = encoded_codeword;

            for (first_bit = 0; first_bit < 38; first_bit = first_bit + 1) begin
                for (second_bit = first_bit + 1;
                     second_bit < 39;
                     second_bit = second_bit + 1) begin
                    codeword_in =
                        original_codeword ^
                        (39'b1 << first_bit) ^
                        (39'b1 << second_bit);
                    #1;

                    check_error_flags_exclusive();

                    if (correctable_error || !uncorrectable_error) begin
                        $fatal(
                            1,
                            "Double-bit error misclassified data=%08h bits=%0d,%0d codeword=%010h",
                            test_data,
                            first_bit,
                            second_bit,
                            codeword_in
                        );
                    end

                    if (corrected_codeword !== codeword_in) begin
                        $fatal(
                            1,
                            "Decoder modified uncorrectable codeword bits=%0d,%0d input=%010h output=%010h",
                            first_bit,
                            second_bit,
                            codeword_in,
                            corrected_codeword
                        );
                    end

                    double_count = double_count + 1;
                end
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("SEED=%d", seed))
            seed = 1;

        if ($value$plusargs("VCD=%s", wave_path)) begin
            $dumpfile(wave_path);
            $dumpvars(0, tb_hamming_decoder);
        end

        rng_seed = seed;
        random_seed_result = $urandom(rng_seed);
        clean_count = 0;
        single_count = 0;
        double_count = 0;
        data_in = 32'b0;
        codeword_in = 39'b0;

        $display("tb_hamming_decoder: seed=%0d", seed);

        check_no_error(32'h0000_0000);
        check_no_error(32'hffff_ffff);
        check_no_error(32'haaaa_aaaa);
        check_no_error(32'h5555_5555);

        check_all_single_errors(32'h0000_0000);
        check_all_single_errors(32'hffff_ffff);
        check_all_single_errors(32'haaaa_aaaa);
        check_all_single_errors(32'h5555_5555);

        for (index = 0; index < 32; index = index + 1) begin
            check_no_error(32'b1 << index);
            check_all_single_errors(32'b1 << index);
        end

        for (index = 0; index < RANDOM_SINGLE_TESTS; index = index + 1) begin
            data_in = $urandom;
            #1;
            check_no_error(data_in);
            check_all_single_errors(data_in);
        end

        check_all_double_errors(32'h0000_0000);
        check_all_double_errors(32'hffff_ffff);
        check_all_double_errors(32'ha5a5_5a5a);
        check_all_double_errors($urandom);

        if (double_count != (4 * 741)) begin
            $fatal(
                1,
                "Double-bit test count mismatch expected=%0d actual=%0d",
                4 * 741,
                double_count
            );
        end

        $display(
            "TEST_PASS tb_hamming_decoder clean=%0d single=%0d double=%0d seed=%0d",
            clean_count,
            single_count,
            double_count,
            seed
        );
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "tb_hamming_decoder timed out");
    end

endmodule
