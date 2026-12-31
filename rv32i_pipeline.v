`timescale 1ns/1ps

module rv32i_pipeline (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] debug_pc,
    output wire [31:0] debug_alu_out
);
    // ---------------- IF Stage ----------------
    reg  [31:0] pc;
    wire [31:0] pc_next, pc_plus4, branch_target;
    wire        pc_src, stall;
    reg  [31:0] imem [0:63];
    wire [31:0] instr_if = imem[pc[7:2]];

    assign pc_plus4 = pc + 32'd4;
    assign pc_next  = pc_src ? branch_target : pc_plus4;
    assign debug_pc = pc;

    always @(posedge clk or posedge rst) begin
        if (rst)          pc <= 32'd0;
        else if (!stall)  pc <= pc_next;
    end

    // IF/ID Pipeline Register
    reg [31:0] if_id_pc, if_id_instr;
    always @(posedge clk or posedge rst) begin
        if (rst || pc_src) begin
            if_id_pc    <= 32'd0;
            if_id_instr <= 32'h00000013; // NOP (ADDI x0, x0, 0)
        end else if (!stall) begin
            if_id_pc    <= pc;
            if_id_instr <= instr_if;
        end
    end

    // ---------------- ID Stage ----------------
    wire [6:0] opcode = if_id_instr[6:0];
    wire [4:0] rs1    = if_id_instr[19:15];
    wire [4:0] rs2    = if_id_instr[24:20];
    wire [4:0] rd     = if_id_instr[11:7];
    wire [2:0] funct3 = if_id_instr[14:12];
    wire [6:0] funct7 = if_id_instr[31:25];

    // Immediate Generator (I, S, B types)
    reg [31:0] imm;
    always @(*) begin
        case (opcode)
            7'b0010011, 7'b0000011: imm = {{20{if_id_instr[31]}}, if_id_instr[31:20]}; // I-type
            7'b0100011:             imm = {{20{if_id_instr[31]}}, if_id_instr[31:25], if_id_instr[11:7]}; // S-type
            7'b1100011:             imm = {{19{if_id_instr[31]}}, if_id_instr[31], if_id_instr[7], if_id_instr[30:25], if_id_instr[11:8], 1'b0}; // B-type
            default:                imm = 32'd0;
        endcase
    end

    // Register File
    reg [31:0] regfile [0:31];
    integer k;
    wire [31:0] rd1 = (rs1 == 0) ? 32'd0 : regfile[rs1];
    wire [31:0] rd2 = (rs2 == 0) ? 32'd0 : regfile[rs2];

    // Control Signals
    reg reg_write_id, mem_read_id, mem_write_id, mem_to_reg_id, alu_src_id, branch_id;
    reg [2:0] alu_op_id;
    always @(*) begin
        reg_write_id = 0; mem_read_id = 0; mem_write_id = 0;
        mem_to_reg_id = 0; alu_src_id = 0; branch_id = 0; alu_op_id = 3'b000;
        case (opcode)
            7'b0110011: begin // R-type
                reg_write_id = 1;
                case ({funct7[5], funct3})
                    4'b0000: alu_op_id = 3'b000; // ADD
                    4'b1000: alu_op_id = 3'b001; // SUB
                    4'b0111: alu_op_id = 3'b010; // AND
                    4'b0110: alu_op_id = 3'b011; // OR
                    4'b0010: alu_op_id = 3'b100; // SLT
                    default: alu_op_id = 3'b000;
                endcase
            end
            7'b0010011: begin reg_write_id = 1; alu_src_id = 1; alu_op_id = 3'b000; end // ADDI
            7'b0000011: begin reg_write_id = 1; mem_read_id = 1; mem_to_reg_id = 1; alu_src_id = 1; end // LW
            7'b0100011: begin mem_write_id = 1; alu_src_id = 1; end // SW
            7'b1100011: begin branch_id = 1; alu_op_id = 3'b001; end // BEQ
            default: ;
        endcase
    end

    // Load-Use Hazard Detection Unit
    reg id_ex_mem_read;
    reg [4:0] id_ex_rd;
    assign stall = id_ex_mem_read && ((id_ex_rd == rs1) || (id_ex_rd == rs2)) && (id_ex_rd != 0);

    // ID/EX Pipeline Register
    reg [31:0] id_ex_pc, id_ex_rd1, id_ex_rd2, id_ex_imm;
    reg [4:0]  id_ex_rs1, id_ex_rs2;
    reg        id_ex_reg_write, id_ex_mem_write, id_ex_mem_to_reg, id_ex_alu_src, id_ex_branch;
    reg [2:0]  id_ex_alu_op;

    always @(posedge clk or posedge rst) begin
        if (rst || stall || pc_src) begin
            id_ex_reg_write <= 0; id_ex_mem_read <= 0; id_ex_mem_write <= 0;
            id_ex_mem_to_reg <= 0; id_ex_alu_src <= 0; id_ex_branch <= 0;
            id_ex_alu_op <= 0; id_ex_rd <= 0; id_ex_rs1 <= 0; id_ex_rs2 <= 0;
            id_ex_pc <= 0; id_ex_rd1 <= 0; id_ex_rd2 <= 0; id_ex_imm <= 0;
        end else begin
            id_ex_reg_write <= reg_write_id; id_ex_mem_read <= mem_read_id;
            id_ex_mem_write <= mem_write_id; id_ex_mem_to_reg <= mem_to_reg_id;
            id_ex_alu_src <= alu_src_id; id_ex_branch <= branch_id;
            id_ex_alu_op <= alu_op_id; id_ex_rd <= rd; id_ex_rs1 <= rs1; id_ex_rs2 <= rs2;
            id_ex_pc <= if_id_pc; id_ex_rd1 <= rd1; id_ex_rd2 <= rd2; id_ex_imm <= imm;
        end
    end

    // ---------------- EX Stage + Data Forwarding ----------------
    reg ex_mem_reg_write, mem_wb_reg_write;
    reg [4:0] ex_mem_rd, mem_wb_rd;
    reg [31:0] ex_mem_alu_out, mem_wb_write_data;

    reg [1:0] fwd_a, fwd_b;
    always @(*) begin
        fwd_a = 2'b00; fwd_b = 2'b00;
        if (ex_mem_reg_write && (ex_mem_rd != 0) && (ex_mem_rd == id_ex_rs1)) fwd_a = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 0) && (mem_wb_rd == id_ex_rs1)) fwd_a = 2'b01;

        if (ex_mem_reg_write && (ex_mem_rd != 0) && (ex_mem_rd == id_ex_rs2)) fwd_b = 2'b10;
        else if (mem_wb_reg_write && (mem_wb_rd != 0) && (mem_wb_rd == id_ex_rs2)) fwd_b = 2'b01;
    end

    wire [31:0] op_a = (fwd_a == 2'b10) ? ex_mem_alu_out :
                       (fwd_a == 2'b01) ? mem_wb_write_data : id_ex_rd1;
    wire [31:0] op_b_raw = (fwd_b == 2'b10) ? ex_mem_alu_out :
                           (fwd_b == 2'b01) ? mem_wb_write_data : id_ex_rd2;
    wire [31:0] op_b = id_ex_alu_src ? id_ex_imm : op_b_raw;

    reg [31:0] alu_res;
    always @(*) begin
        case (id_ex_alu_op)
            3'b000: alu_res = op_a + op_b;
            3'b001: alu_res = op_a - op_b;
            3'b010: alu_res = op_a & op_b;
            3'b011: alu_res = op_a | op_b;
            3'b100: alu_res = ($signed(op_a) < $signed(op_b)) ? 32'd1 : 32'd0;
            default: alu_res = 32'd0;
        endcase
    end

    assign branch_target = id_ex_pc + id_ex_imm;
    assign pc_src        = id_ex_branch && (op_a == op_b_raw);
    assign debug_alu_out = alu_res;

    // EX/MEM Pipeline Register
    reg [31:0] ex_mem_rd2;
    reg        ex_mem_mem_read, ex_mem_mem_write, ex_mem_mem_to_reg;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            ex_mem_reg_write <= 0; ex_mem_mem_read <= 0; ex_mem_mem_write <= 0;
            ex_mem_mem_to_reg <= 0; ex_mem_rd <= 0; ex_mem_alu_out <= 0; ex_mem_rd2 <= 0;
        end else begin
            ex_mem_reg_write <= id_ex_reg_write; ex_mem_mem_read <= id_ex_mem_read;
            ex_mem_mem_write <= id_ex_mem_write; ex_mem_mem_to_reg <= id_ex_mem_to_reg;
            ex_mem_rd <= id_ex_rd; ex_mem_alu_out <= alu_res; ex_mem_rd2 <= op_b_raw;
        end
    end

    // ---------------- MEM Stage ----------------
    reg [31:0] dmem [0:63];
    wire [31:0] mem_read_data = ex_mem_mem_read ? dmem[ex_mem_alu_out[7:2]] : 32'd0;
    always @(posedge clk) begin
        if (ex_mem_mem_write) dmem[ex_mem_alu_out[7:2]] <= ex_mem_rd2;
    end

    // MEM/WB Pipeline Register
    reg [31:0] mem_wb_alu_out, mem_wb_mem_data;
    reg        mem_wb_mem_to_reg;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            mem_wb_reg_write <= 0; mem_wb_mem_to_reg <= 0;
            mem_wb_rd <= 0; mem_wb_alu_out <= 0; mem_wb_mem_data <= 0;
        end else begin
            mem_wb_reg_write <= ex_mem_reg_write; mem_wb_mem_to_reg <= ex_mem_mem_to_reg;
            mem_wb_rd <= ex_mem_rd; mem_wb_alu_out <= ex_mem_alu_out; mem_wb_mem_data <= mem_read_data;
        end
    end

    // ---------------- WB Stage ----------------
    always @(*) begin
        mem_wb_write_data = mem_wb_mem_to_reg ? mem_wb_mem_data : mem_wb_alu_out;
    end
    always @(posedge clk) begin
        if (rst) begin
            for (k = 0; k < 32; k = k + 1) regfile[k] <= 32'd0;
        end else if (mem_wb_reg_write && (mem_wb_rd != 0)) begin
            regfile[mem_wb_rd] <= mem_wb_write_data;
        end
    end
endmodule
