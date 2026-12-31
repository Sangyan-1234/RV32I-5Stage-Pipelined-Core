`timescale 1ns/1ps

module tb_rv32i;
    reg clk = 0, rst = 1;
    wire [31:0] debug_pc, debug_alu_out;

    always #5 clk = ~clk;

    rv32i_pipeline dut (
        .clk(clk), .rst(rst),
        .debug_pc(debug_pc), .debug_alu_out(debug_alu_out)
    );

    integer i;
    initial begin
        $dumpfile("rv32i.vcd");
        $dumpvars(0, tb_rv32i);

        // Initialize instruction memory with NOPs
        for (i = 0; i < 64; i = i + 1) dut.imem[i] = 32'h00000013;

        // Program:
        // 0: ADDI x1, x0, 10    -> x1 = 10
        // 1: ADDI x2, x0, 20    -> x2 = 20
        // 2: ADD  x3, x1, x2    -> x3 = 30 (tests EX-EX forwarding)
        // 3: SW   x3, 0(x0)     -> dmem[0] = 30
        // 4: LW   x4, 0(x0)     -> x4 = 30
        // 5: ADD  x5, x4, x1    -> x5 = 40 (tests Load-Use stall!)
        dut.imem[0] = 32'h00A00093;
        dut.imem[1] = 32'h01400113;
        dut.imem[2] = 32'h002081B3;
        dut.imem[3] = 32'h00302023;
        dut.imem[4] = 32'h00002203;
        dut.imem[5] = 32'h001202B3;

        #15 rst = 0;
        #200;

        $display("x1=%0d (exp 10), x2=%0d (exp 20), x3=%0d (exp 30), x4=%0d (exp 30), x5=%0d (exp 40)",
                 dut.regfile[1], dut.regfile[2], dut.regfile[3], dut.regfile[4], dut.regfile[5]);
        if (dut.regfile[3] == 30 && dut.regfile[5] == 40)
            $display("==== RV32I PIPELINE PASSED ====");
        else
            $display("==== RV32I PIPELINE FAILED ====");
        $finish;
    end
endmodule
