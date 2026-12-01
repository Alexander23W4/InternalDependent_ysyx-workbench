module ysyx_26040135_dbg_register(
    input clock,
    input reset,
    input wen,
    input ren,
    
    input [4:0] raddr1,   // rs1
    input [4:0] raddr2,   // rs2
    input [4:0] waddr,    // rd 

    input [31:0] wdata, 
    output reg [31:0] rdata1,  
    output reg [31:0] rdata2
);

    reg [31:0] gpr [15:0];
    wire [3:0] raddr1_idx = raddr1[3:0];
    wire [3:0] raddr2_idx = raddr2[3:0];
    wire [3:0] waddr_idx = waddr[3:0];

    wire wen_r = wen & (|waddr_idx);

    // ⭐ 所有 gpr 只在同一个 always 块里写, 避免 MULTIDRIVEN:
    //    x0 恒为 0, 其余按下标写, 读也放在同一块里
    integer i;
    always @(posedge clock or posedge reset) begin
        if(reset) begin
            for (i = 0; i < 16; i = i + 1)
                gpr[i] <= 32'b0;
        end else begin
            if(wen_r) gpr[waddr_idx] <= wdata;
            gpr[0] <= 32'b0;            // x0 恒为 0 (wen_r 已把写 x0 屏蔽)
            if(ren) begin
                rdata1 <= gpr[raddr1_idx];
                rdata2 <= gpr[raddr2_idx];
            end
        end
    end

endmodule


