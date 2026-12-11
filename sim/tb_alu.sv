// ============================================================================
// tb_alu.sv -- randomised + corner-case test of alu.sv vs a behavioural model
//
// For each of the 8 operations: a fixed list of corner-case operand pairs
// (0, 1, -1, 0x7FFF, 0x8000, ... crossed with each other, plus every shift
// amount 0..15 with junk in b[15:4]) followed by N_RANDOM random vectors.
// ============================================================================
module tb_alu;

  localparam int N_RANDOM = 20000;      // random vectors per operation

  logic [15:0] a, b, y;
  logic [2:0]  op;

  alu dut (.a(a), .b(b), .alu_op(op), .y(y));

  int fails = 0;
  int total = 0;
  int op_fails [0:7];
  int op_total [0:7];

  // Behavioural model written directly from SPEC section 4
  function automatic logic [15:0] model(input logic [2:0] f,
                                        input logic [15:0] x, input logic [15:0] z);
    int sx, sz;
    sx = $signed(x);
    sz = $signed(z);
    case (f)
      3'd0: model = x + z;
      3'd1: model = x - z;
      3'd2: model = x & z;
      3'd3: model = x | z;
      3'd4: model = x ^ z;
      3'd5: model = x << (z % 16);
      3'd6: model = x >> (z % 16);
      3'd7: model = (sx < sz) ? 16'd1 : 16'd0;
      default: model = 16'hxxxx;
    endcase
  endfunction

  task automatic apply(input logic [2:0] f, input logic [15:0] x, input logic [15:0] z);
    logic [15:0] exp;
    op = f; a = x; b = z;
    #1;
    exp = model(f, x, z);
    total++; op_total[f]++;
    if (y !== exp) begin
      fails++; op_fails[f]++;
      if (fails <= 20)
        $display("FAIL: op=%0d a=0x%04h b=0x%04h -> y=0x%04h expected 0x%04h", f, x, z, y, exp);
    end
  endtask

  function automatic string opname(input int k);
    case (k)
      0: opname = "ADD"; 1: opname = "SUB"; 2: opname = "AND"; 3: opname = "OR ";
      4: opname = "XOR"; 5: opname = "SLL"; 6: opname = "SRL"; default: opname = "SLT";
    endcase
  endfunction
  logic [15:0] corners [0:9];
  int f, i, j;
  int seed = 32'h00C0FFEE;               // fixed seed -> reproducible

  initial begin
    corners[0] = 16'h0000; corners[1] = 16'h0001; corners[2] = 16'hFFFF;
    corners[3] = 16'h7FFF; corners[4] = 16'h8000; corners[5] = 16'h8001;
    corners[6] = 16'h00FF; corners[7] = 16'hFF00; corners[8] = 16'h5555;
    corners[9] = 16'hAAAA;
    for (i = 0; i < 8; i++) begin op_fails[i] = 0; op_total[i] = 0; end

    for (f = 0; f < 8; f++) begin
      // corner x corner
      for (i = 0; i < 10; i++)
        for (j = 0; j < 10; j++)
          apply(f[2:0], corners[i], corners[j]);
      // every shift amount, with and without junk in the upper bits of b
      for (i = 0; i < 16; i++) begin
        apply(f[2:0], 16'h8001, i[15:0]);
        apply(f[2:0], 16'hA5C3, {12'hABC, i[3:0]});
      end
      // random vectors
      for (i = 0; i < N_RANDOM; i++)
        apply(f[2:0], $random(seed), $random(seed));
    end

    for (f = 0; f < 8; f++)
      $display("%s: %0d vectors, %0d failures -> %s", opname(f), op_total[f], op_fails[f],
               op_fails[f] == 0 ? "PASS" : "FAIL");
    $display("============================================");
    if (fails == 0) $display("ALL TESTS PASSED (%0d ALU vectors)", total);
    else            $display("%0d TEST(S) FAILED out of %0d vectors", fails, total);
    $display("============================================");
    $finish;
  end

endmodule
