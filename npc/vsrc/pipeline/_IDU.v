/*
设计:
提前做imm位扩展 & 提前做rs1和rs2的读取

在IDU进行RAW阻塞并且读取rdata2, 如果有bypass数据可以用, 则直接发送bypass的数据代替rdata2
*/

/* verilator lint_on UNUSEDSIGNAL */
module ysyx_26040135_IDU(
    input [31:0] in_pc,
    input [31:0] in_instr,
    input in_valid,
    output in_ready,

    output out_valid,
    input out_ready,
    output reg [31:0] out_pc,   // 这个pc可以赋值mepc

    input taken,
    output taken_out,
    
    input ifu_exception_0,
    input ifu_exception_1,

// opcodes  
// === Arithmetic & Logical (Integer Register-Immediate Instructions) ===
    output reg addi,
    output reg slti,
    output reg sltiu,
    output reg xori,
    output reg ori,
    output reg andi,
    output reg slli,
    output reg srli,
    output reg srai,

    // === Arithmetic & Logical (Integer Register-Register Instructions) ===
    output reg add,
    output reg sub,
    output reg sll,
    output reg slt,
    output reg sltu,
    output reg xor_inst, 
    output reg srl,
    output reg sra,
    output reg or_inst,  
    output reg and_inst, 

    // === Load & Store Instructions ===
    output reg lb,
    output reg lh,
    output reg lw,
    output reg lbu,
    output reg lhu,
    output reg sb,
    output reg sh,
    output reg sw,

    // === Conditional Branch Instructions ===
    output reg beq,
    output reg bne,
    output reg blt,
    output reg bge,
    output reg bltu,
    output reg bgeu,

    // === Jump Instructions ===
    output reg jal,
    output reg jalr,

    // === Upper Immediate Instructions ===
    output reg lui,
    output reg auipc,

    // === System & Environment Instructions ===
    output reg ebreak,
    output reg ecall,

    // === Previledged Instructions ===
    output reg csrrw,
    output reg csrrs,
    output reg csrrc,
    output reg mret,

    output reg fence_i,

    output reg exception_0,
    output reg exception_1,
    output reg exception_2,

// oprands  
    output reg[4:0] rd,
    // 这两个只给GPR传
    output reg[4:0] rs1,
    output reg[4:0] rs2,

// ⭐ 一条指令只用一个立即数, 在这里就按指令类型选好
    output reg[31:0] imm,

    output [31:0] out_instr
);

    assign in_ready  = out_ready;
    assign out_valid = in_valid;

    assign out_instr = in_instr;
    assign taken_out = taken;


    wire [6:0] opcode = in_instr[6:0];
    wire [2:0] funct3 = in_instr[14:12];
    wire [6:0] funct7 = in_instr[31:25];

    wire [31:0] immI_w   = {{20{in_instr[31]}}, in_instr[31:20]};
    wire [31:0] immU_w   = {in_instr[31:12], 12'b0};
    wire [31:0] immS_w   = {{20{in_instr[31]}}, in_instr[31:25], in_instr[11:7]};
    wire [31:0] immB_w   = {{20{in_instr[31]}}, in_instr[7], in_instr[30:25], in_instr[11:8], 1'b0};
    wire [31:0] immJ_w   = {{12{in_instr[31]}}, in_instr[19:12], in_instr[20], in_instr[30:21], 1'b0};
    wire [31:0] immCSR_w = {20'b0, in_instr[31:20]};

    reg [31:0] imm_w;
    always @(*) begin   // 选并阵
        case(opcode)
            7'b0110111: imm_w = immU_w;     // lui
            7'b0010111: imm_w = immU_w;     // auipc
            7'b1101111: imm_w = immJ_w;     // jal
            7'b1100011: imm_w = immB_w;     // branch
            7'b0100011: imm_w = immS_w;     // store
            7'b1110011: imm_w = immCSR_w;   // CSR
            default:    imm_w = immI_w;     // I-type / jalr / load
        endcase
    end


    always @(*) begin
        out_pc = in_pc;

        rd  = in_instr[11:7];
        rs1 = in_instr[19:15];
        rs2 = in_instr[24:20];

        imm = imm_w;

        addi     = 1'b0;
        slti     = 1'b0;
        sltiu    = 1'b0;
        xori     = 1'b0;
        ori      = 1'b0;
        andi     = 1'b0;
        slli     = 1'b0;
        srli     = 1'b0;
        srai     = 1'b0;

        add      = 1'b0;
        sub      = 1'b0;
        sll      = 1'b0;
        slt      = 1'b0;
        sltu     = 1'b0;
        xor_inst = 1'b0;
        srl      = 1'b0;
        sra      = 1'b0;
        or_inst  = 1'b0;
        and_inst = 1'b0;

        lb       = 1'b0;
        lh       = 1'b0;
        lw       = 1'b0;
        lbu      = 1'b0;
        lhu      = 1'b0;
        sb       = 1'b0;
        sh       = 1'b0;
        sw       = 1'b0;

        beq      = 1'b0;
        bne      = 1'b0;
        blt      = 1'b0;
        bge      = 1'b0;
        bltu     = 1'b0;
        bgeu     = 1'b0;

        jal      = 1'b0;
        jalr     = 1'b0;

        lui      = 1'b0;
        auipc    = 1'b0;

        ebreak   = 1'b0;
        ecall    = 1'b0;

        csrrw    = 1'b0;
        csrrs    = 1'b0;
        csrrc    = 1'b0;
        mret     = 1'b0;

        fence_i  = 1'b0;

        exception_0 = 1'b0;
        exception_1 = 1'b0;
        exception_2 = 1'b0;


        case(opcode)
            7'b0000000: begin   // exception 
                if(|in_instr[31:7] == 1'b0) begin
                    if(ifu_exception_0) begin
                        exception_0 = 1'b1;
                    end
                    else if(ifu_exception_1) begin
                        exception_1 = 1'b1;
                    end else begin
                        exception_2 = 1'b1;
                    end
                end else begin
                    exception_2 = 1'b1;
                end
            end

            7'b0001111: begin    // imm[11:0] rs1 001 rd 0001111 FENCE.I
                if(funct3 == 3'b001) begin
                    fence_i = 1'b1; 
                end else begin
                    exception_2 = 1'b1;
                end
            end  

            // === Upper Immediate ===
            7'b0010111: auipc = 1'b1;
            7'b0110111: lui = 1'b1;

            // === Jump ===
            7'b1101111: jal = 1'b1;
            7'b1100111: jalr = 1'b1;

            // === Branch ===
            7'b1100011: begin
                case(funct3)
                    3'b000: beq = 1'b1;
                    3'b001: bne = 1'b1;
                    3'b100: blt = 1'b1;
                    3'b101: bge = 1'b1;
                    3'b110: bltu = 1'b1;
                    3'b111: bgeu = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Load ===
            7'b0000011: begin
                case(funct3)
                    3'b000: lb = 1'b1;
                    3'b001: lh = 1'b1;
                    3'b010: lw = 1'b1;
                    3'b100: lbu = 1'b1;
                    3'b101: lhu = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Store ===
            7'b0100011: begin
                case(funct3)
                    3'b000: sb = 1'b1;
                    3'b001: sh = 1'b1;
                    3'b010: sw = 1'b1;
                    default: exception_2 = 1'b1;
                endcase
            end

            // === Register-Immediate (I-type) ===
            7'b0010011: begin
                case(funct3)
                    3'b000: addi = 1'b1;
                    3'b010: slti = 1'b1;
                    3'b011: sltiu = 1'b1;
                    3'b100: xori = 1'b1;
                    3'b110: ori = 1'b1;
                    3'b111: andi = 1'b1;
                    3'b001: begin
                        if(|funct7 == 0) begin
                            slli = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end 
                    3'b101: begin
                        if(|funct7 == 0) begin
                            srli = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            srai = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    default: exception_2 = 1'b1;
                endcase
            end

            // === Register-Register (R-type) ===
            7'b0110011: begin
                case(funct3)
                    3'b000: begin
                        if(|funct7 == 0) begin
                            add = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            sub = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b001: begin
                        if(|funct7 == 0) begin
                            sll = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    
                    3'b010: begin
                        if(|funct7 == 0) begin
                            slt = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b011: begin
                        if(|funct7 == 0) begin
                            sltu = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b100: begin
                        if(|funct7 == 0) begin
                            xor_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end
                    3'b101: begin
                        if(|funct7 == 0) begin
                            srl = 1'b1;
                        end
                        else if(funct7 == 7'b0100000) begin
                            sra = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    3'b110: begin
                        if(|funct7 == 0) begin
                            or_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    3'b111: begin
                        if(|funct7 == 0) begin
                            and_inst = 1'b1;
                        end else begin
                            exception_2 = 1'b1;
                        end
                    end

                    default: exception_2 = 1'b1;
                endcase
            end

            // === System ===
            7'b1110011: begin
                if (in_instr[31:7] == 25'b0000000000010000000000000) ebreak = 1'b1;
                else if (in_instr[31:7] == 25'b0011000000100000000000000) mret = 1'b1;
                else if (|in_instr[31:7] == 0) ecall = 1'b1;
                else if (funct3 == 3'b001) csrrw = 1'b1;
                else if (funct3 == 3'b010) csrrs = 1'b1;
                else if (funct3 == 3'b011) csrrc = 1'b1; 
                else begin
                    exception_2 = 1'b1;
                end
            end

            default: exception_2 = 1'b1;
        endcase
    end


`ifdef NPC_PIPE_DEBUG
    always @(*) begin
        if (in_valid && (in_pc == 32'ha0017ff0))
            $display("[IDU] in_pc=%08x in_instr=%08x exception_2=%b", in_pc, in_instr, exception_2);
    end
`endif
endmodule
/* verilator lint_on UNUSEDSIGNAL */

