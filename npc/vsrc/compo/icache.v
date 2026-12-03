module ysyx_26040135_AXI_ICACHE (

    input clock,
    input reset,

    input  fetch_valid,
    output logic instr_valid,
    output logic [31:0] instr,
    output logic [1:0]  fetch_error,
    input  [31:0] fetch_addr,

    output logic [31:0] mbus_araddr,
    output logic [3:0]  mbus_arid,
    output logic [7:0]  mbus_arlen,
    output logic [2:0]  mbus_arsize,
    output logic [1:0]  mbus_arburst,
    output logic        mbus_arvalid,
    input  logic        mbus_arready,

    input  logic [31:0] mbus_rdata,
    input  logic [3:0]  mbus_rid,
    input  logic [1:0]  mbus_rresp,
    input  logic        mbus_rlast,
    input  logic        mbus_rvalid,
    output logic        mbus_rready,

    input  icache_flush
);

    `define ysyx_26040135_ICACHE_LINE_BYTES 16      // 对应 OFFSET
    `define ysyx_26040135_ICACHE_LINE_AMT   8       // 对应 INDEX

    parameter ICACHE_LINE_BYTES = `ysyx_26040135_ICACHE_LINE_BYTES;
    parameter ICACHE_LINE_AMT   = `ysyx_26040135_ICACHE_LINE_AMT;

    localparam OFFSET_LEN      = $clog2(ICACHE_LINE_BYTES);
    localparam INDEX_LEN       = $clog2(ICACHE_LINE_AMT);
    localparam TAG_LEN         = 32 - INDEX_LEN - OFFSET_LEN;

    localparam CACHE_LINE_BITS = ICACHE_LINE_BYTES * 8;
    localparam LINE_WORDS      = ICACHE_LINE_BYTES / 4;        // 突发拍数
    localparam BEAT_LEN        = (LINE_WORDS > 1) ? $clog2(LINE_WORDS) : 1;   // beat计数信号需要多长
    localparam [7:0] ARLEN     = 8'(LINE_WORDS - 1);    // arlen设置成 n-1


    logic [CACHE_LINE_BITS-1:0] icache [0:ICACHE_LINE_AMT-1];
    logic [TAG_LEN-1:0]         tag    [0:ICACHE_LINE_AMT-1];    // 不同tag相同index都可以占据同一个set
    logic                       valid  [0:ICACHE_LINE_AMT-1];

    logic [1:0]            rresp_save;
    logic [BEAT_LEN-1:0]   beat;

    logic [TAG_LEN-1:0]    current_tag;       // 每个set要存下来一个tag来说明现在是哪个tag的这个index占据此set
    logic [INDEX_LEN-1:0]  current_index;     // index是用来判断 选取/存储到 哪个set的
    logic [31:0]           current_word;

    assign current_tag   = fetch_addr[31:INDEX_LEN+OFFSET_LEN];
    assign current_index = fetch_addr[INDEX_LEN+OFFSET_LEN-1:OFFSET_LEN];
    assign current_word  = 32'(fetch_addr[OFFSET_LEN-1:0]) >> 2;

    wire [31:0] line_addr = {fetch_addr[31:OFFSET_LEN], {OFFSET_LEN{1'b0}}};   // 突发的读的起始地址 offset对齐

    // 数组读取使用连续赋值，组合块只读取选出的结果。
    wire [TAG_LEN-1:0] lookup_tag;
    wire               lookup_valid;
    wire [31:0]        lookup_instr;

    assign lookup_tag   = tag[current_index];
    assign lookup_valid = valid[current_index];
    assign lookup_instr = icache[current_index][current_word*32 +: 32];

    typedef enum logic [1:0] {
        IDLE,
        MISS_AR,
        MISS_R
    } state_t;

    state_t state, next;

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            state <= IDLE;
            rresp_save <= 2'b00;

            for (int i = 0; i < ICACHE_LINE_AMT; i++) begin
                valid[i] <= 1'b0;
            end
        end else begin
            state <= next;

            if (state == IDLE && fetch_valid) begin
                rresp_save <= 2'b00;
            end

            if (state == MISS_AR) begin
                beat <= '0;
            end

            if (icache_flush) begin
                for (int i = 0; i < ICACHE_LINE_AMT; i++) begin
                    valid[i] <= 1'b0;
                end
            end

            if (state == MISS_R && mbus_rvalid) begin
                if (mbus_rresp == 2'b00) begin
                    icache[current_index][beat*32 +: 32] <= mbus_rdata;

                    if (mbus_rlast) begin
                        valid[current_index] <= 1'b1;
                        tag[current_index]   <= current_tag;
                    end
                end else begin
                    rresp_save <= mbus_rresp;
                end

                beat <= mbus_rlast ? '0 : beat + 1'b1;
            end
        end
    end

    always @(*) begin
        next = state;

        mbus_arvalid = (state === MISS_AR);
        mbus_rready  = (state === MISS_R) && (mbus_rvalid === 1'b1);
        mbus_araddr  = line_addr;
        mbus_arid    = 4'b0000;
        mbus_arlen   = ARLEN;
        mbus_arsize  = 3'b010;  // 每拍 4 字节
        mbus_arburst = 2'b01;   // INCR

        fetch_error = 2'b00;
        instr = 32'b0;

        case (state)
            IDLE: begin
                if(fetch_valid) begin
                    if(fetch_addr[1:0] != 2'b00) begin
                        instr_valid = 1'b1;
                        fetch_error = 2'b01;
                    end
                    else if(rresp_save != 2'b00) begin
                        instr_valid = 1'b1;
                        fetch_error = 2'b10;
                    end
                    else if(current_tag == lookup_tag && lookup_valid == 1'b1) begin    // cache hit
                        instr_valid = 1'b1;
                        instr = lookup_instr; 
                    end else begin
                        instr_valid = 1'b0;
                        next = MISS_AR;     // cache miss
                    end
                end else begin
                    instr_valid = 1'b0;
                end
            end
            MISS_AR: begin
                instr_valid = 1'b0;
                if (mbus_arready) begin
                    next = MISS_R;
                end
            end

            MISS_R: begin
                instr_valid = 1'b0;
                if(mbus_rvalid && mbus_rlast) begin
                    next = IDLE;   // 这里icache处理完cache miss, 直接回到IDLE去读一遍给IFU
                end
            end

            default: begin
                instr_valid = 1'b0;
            end
        endcase
    end

endmodule