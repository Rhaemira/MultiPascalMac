// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testPascalConstTypeSharedParameterlessProcedureAndForallSynchronization() throws {
        let machine = try run("""
        program RankSortParallel;

        const
          N = 8;

        type
          ArrType = array[1..N] of Integer;

        shared
          A, Sorted: ArrType;
          rank: array[1..N] of Integer;

        procedure RankSortPar;
        var
          i, j: Integer;
        begin
          forall i := 1 to N do
          begin
            rank[i] := 1;
            forall j := 1 to N do
            begin
              if (A[j] < A[i]) or ((A[j] = A[i]) and (j < i)) then
                rank[i] := rank[i] + 1;
            end;
          end;

          forall i := 1 to N do
            Sorted[rank[i]] := A[i];
        end;

        var
          i: Integer;
        begin
          A[1] := 5; A[2] := 2; A[3] := 8; A[4] := 1;
          A[5] := 9; A[6] := 3; A[7] := 7; A[8] := 4;
          RankSortPar;
          for i := 1 to N do Write(Sorted[i], ' ');
          WriteLn;
        end.
        """, input: nil)
        XCTAssertEqual(machine.output, "1 2 3 4 5 7 8 9 \n")
    }

    func testBasicProgramAndVarDeclaration() throws {
        let machine = try run("""
        program Test;
        var x: Integer;
        begin
          x := 2 + 3 * 4;
          writeln(x);
        end.
        """)
        XCTAssertEqual(machine.output, "14\n")
    }

    func testForLoop() throws {
        let machine = try run("""
        program Test;
        var x, sum: Integer;
        begin
          sum := 0;
          for x := 1 to 5 do sum += x;
          writeln(sum);
        end.
        """)
        XCTAssertEqual(machine.output, "15\n")
    }

    func testCharacterLiteralsOrdinalBuiltinsAndOrdinalForLoops() throws {
        let machine = try run("""
        program Ordinals;
        var ch: Char;
        var flag: Boolean;
        begin
          ch := 'A';
          writeln(ch, ' ', ord(ch), ' ', ord('A'), ' ', succ(ch), ' ', pred(succ(ch)));
          for ch := 'A' to 'C' do write(ch);
          writeln;
          for flag := false to true do writeln(flag);
        end.
        """)
        XCTAssertEqual(machine.output, "A 65 65 B A\nABC\nFALSE\nTRUE\n")
    }

    func testForLoopRejectsUndeclaredVariable() throws {
        XCTAssertThrowsError(try compile("""
        program MissingLoopVariable;
        begin
          for i := 1 to 3 do writeln(i);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("Error in Variable Name"))
        }
    }

    func testForLoopRejectsNonOrdinalVariableType() throws {
        XCTAssertThrowsError(try compile("""
        program RealLoopVariable;
        var r: Real;
        begin
          for r := 1 to 3 do writeln(r);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("FOR loop variable must have an ordinal type"))
        }
    }

    func testOrdinalForLoopDoesNotStepPastTerminalInteger() throws {
        let machine = try run("""
        program Terminal;
        var i: Integer;
        begin
          for i := 9223372036854775806 to 9223372036854775807 do write(i, ' ');
          writeln;
        end.
        """)
        XCTAssertEqual(machine.output, "9223372036854775806 9223372036854775807 \n")
    }

    func testInvalidNumericBuiltinArgumentIsRejectedAtCompileTime() throws {
        XCTAssertThrowsError(try compile("""
        program InvalidBuiltin;
        var value: Integer;
        begin
          value := abs(true);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("ABS") ||
                          String(describing: error).contains("numeric"))
        }
    }

    func testFunction() throws {
        let source = """
        program Test;
        function DoubleIt(x: Integer): Integer;
        begin
          DoubleIt := x * 2;
        end;
        var result: Integer;
        begin
          result := DoubleIt(21);
          writeln(result);
        end.
        """
        let program = try compile(source)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(machine.output, "42\n")
    }

    func testArrayIndex() throws {
        let machine = try run("""
        program Test;
        var a: array [1..4] of Integer;
        begin
          a[1] := 10;
          a[4] := 40;
          writeln(a[1]);
          writeln(a[4]);
        end.
        """)
        XCTAssertEqual(machine.output, "10\n40\n")
    }

    func testWriteMultipleItems() throws {
        let machine = try run("""
        program Test;
        begin
          writeln(1, ' ', 2);
        end.
        """)
        XCTAssertEqual(machine.output, "1 2\n")
    }

    func testSelfAndMyID() throws {
        let machine = try run("""
        program Test;
        begin
          writeln(%self, ' ', %myid);
          fork writeln(%self, ' ', %myid);
          join;
        end.
        """)
        XCTAssertEqual(machine.output, "0 0\n1 1\n")
    }

    func testStatementBlockLocalDeclarations() throws {
        let machine = try run("""
        program Test;
        var result: Integer;
        begin
          var local: Integer;
          begin
            local := 9;
            result := local + 1;
          end;
          writeln(result);
        end.
        """)
        XCTAssertEqual(machine.output, "10\n")
    }

    func testPointer() throws {
        let machine = try run("""
        program Test;
        var p: ^Integer;
        begin
          new(p);
          p^ := 7;
          writeln(p^);
          dispose(p);
        end.
        """)
        XCTAssertEqual(machine.output, "7\n")
    }

    func testLocalArrayBlock() throws {
        let machine = try run("""
        program Test;
        procedure Local();
        var a: array [1..2] of Integer;
        begin
          a[1] := 11;
          a[2] := 22;
          writeln(a[1], ' ', a[2]);
        end;
        begin
          Local();
        end.
        """)
        XCTAssertEqual(machine.output, "11 22\n")
    }

    func testStringLiteralPreservesWholeText() throws {
        let machine = try run("""
        program Strings;
        begin
          writeln('Parent: ', 7, ' child');
        end.
        """)
        XCTAssertEqual(machine.output, "Parent: 7 child\n")
    }

    func testWhileRepeatAndCaseControlFlow() throws {
        let machine = try run("""
        program ControlFlow;
        var x, i, result: Integer;
        begin
          x := 0;
          while x < 3 do x := x + 1;
          i := 0;
          repeat i := i + 1 until i = 2;
          case i of
            1: result := 10;
            2: result := 20;
          else
            result := 30;
          end;
          writeln(x, ' ', i, ' ', result);
        end.
        """)
        XCTAssertEqual(machine.output, "3 2 20\n")
    }

    func testRecordFieldsAndArrayDimensions() throws {
        let machine = try run("""
        program CompositeValues;
        type Pair = record Left: Integer; Right: Integer; end;
        var p: Pair;
        var grid: array[1..2, 1..2] of Integer;
        begin
          p.Left := 4;
          p.Right := 6;
          grid[2,1] := p.Left + p.Right;
          writeln(grid[2,1]);
        end.
        """)
        XCTAssertEqual(machine.output, "10\n")
    }

    func testRecursiveFunctionAndBuiltinMath() throws {
        let machine = try run("""
        program RecursiveFunction;
        function Fact(n: Integer): Integer;
        begin
          if n <= 1 then Fact := 1 else Fact := n * Fact(n - 1);
        end;
        begin
          writeln(Fact(5), ' ', abs(-3), ' ', sqr(4), ' ', odd(7));
        end.
        """)
        XCTAssertEqual(machine.output, "120 3 16 TRUE\n")
    }

    func testWriteFieldWidthAndParameterlessWriteLn() throws {
        let machine = try run("""
        program Formatting;
        begin
          write(12:4);
          writeln;
        end.
        """)
        XCTAssertEqual(machine.output, "  12\n")
    }

    func testPascalOperatorPrecedenceMixedRealsAndBooleanOperators() throws {
        let machine = try run("""
        program Precedence;
        var r: Real;
        begin
          r := 1 + 2.5;
          if 2 + 3 * 4 = 14 and 1 + 2 > 2 then
            writeln(r, ' ', 2 + 3 * 4, ' ', true and false)
          else
            writeln('BAD');
        end.
        """)
        XCTAssertEqual(machine.output, "3.5 14 FALSE\n")
    }

    func testBooleanValuesComparisonsAndBuiltinTypes() throws {
        let machine = try run("""
        program BooleanTypes;
        var a, b, c: Boolean;
        var integerResult: Integer;
        var realResult: Real;
        begin
          a := true and false;
          b := true xor false;
          c := odd(3);
          integerResult := 6 and 3;
          realResult := abs(-2.5) + sqr(1.5);
          writeln(a, ' ', b, ' ', c, ' ', true <> true, ' ', false <> true, ' ', true <= true, ' ', false < true);
          writeln(integerResult, ' ', realResult);
        end.
        """)
        XCTAssertEqual(machine.output, "FALSE TRUE TRUE FALSE TRUE TRUE TRUE\n2 4.75\n")
    }

    func testRealToIntegerAssignmentIsRejectedAtCompileTime() throws {
        XCTAssertThrowsError(try compile("""
        program RealToIntegerOverflow;
        var x: Integer;
        begin
          x := 1e308;
          writeln(x);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("Cannot assign value of type real to integer"))
        }
    }

    func testProcedureLocalsStartWithDefaults() throws {
        let machine = try run("""
        program Test;
        procedure P(base: Integer);
        var a: array [1..3] of Integer;
            i: Integer;
        begin
          i := i + base;
          a[2] := a[1] + 5;
          writeln(i, ' ', a[2]);
        end;
        begin
          P(4);
        end.
        """)
        XCTAssertEqual(machine.output, "4 5\n")
    }

    func testVarParameterUpdatesCallersLocal() throws {
        // The callee has a local of its own in the slot the caller's variable uses,
        // so resolving the reference in the wrong frame would silently print 10.
        let machine = try run("""
        program Test;
        procedure Bump(var n: Integer);
        var own: Integer;
        begin
          own := 99;
          n := n + 1;
        end;
        procedure Outer;
        var k: Integer;
        begin
          k := 10;
          Bump(k);
          writeln(k);
        end;
        begin
          Outer;
        end.
        """)
        XCTAssertEqual(machine.output, "11\n")
    }


    func testNewInitializesPointerToRecordAndArrayWithTypedDefaults() throws {
        let machine = try run("""
        program NewDefaults;
        type Pair = record Count: Integer; Enabled: Boolean; end;
             Numbers = array [1..2] of Integer;
        var pairPointer: ^Pair;
            numbersPointer: ^Numbers;
        begin
          new(pairPointer);
          new(numbersPointer);
          writeln(pairPointer^.Count, ' ', pairPointer^.Enabled, ' ', numbersPointer^);
        end.
        """)
        XCTAssertEqual(machine.output, "0 FALSE 0 0\n")
    }

    func testNewAllocatesFreshCell() throws {
        let machine = try run("""
        program Test;
        var p, q: ^Integer;
        begin
          new(p);
          p^ := 1;
          q := p;
          new(p);
          p^ := 2;
          writeln(q^, ' ', p^);
        end.
        """)
        XCTAssertEqual(machine.output, "1 2\n")
    }

    func testParameterlessFunctionCallWithoutParentheses() throws {
        let machine = try run("""
        program Test;
        function Answer: Integer;
        begin
          Answer := 42;
        end;
        var x: Integer;
        begin
          x := Answer + 1;
          writeln(x);
        end.
        """)
        XCTAssertEqual(machine.output, "43\n")
    }


    func testWriteFieldWidthAndDecimalsAreClamped() {
        let output = Format.write(.real(1.25), width: 100_000, decimals: 100_000)
        XCTAssertLessThanOrEqual(output.count, 256)
        XCTAssertEqual(output.count, 256)
    }



    func testIntegerExpressionIsNotAcceptedAsBooleanCondition() throws {
        XCTAssertThrowsError(try compile("""
        program IntegerCondition;
        begin
          if 1 then writeln('bad');
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("BOOLEAN"), String(describing: error))
        }
    }

    func testCaseWithoutMatchingArmRaisesUndefinedCase() throws {
        let program = try compile("""
        program UndefinedCase;
        var value: Integer;
        begin
          value := 7;
          case value of
            1: writeln('one');
          end;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        guard case .runtimeError(let message) = machine.run() else {
            return XCTFail("An unmatched CASE without ELSE must fail")
        }
        XCTAssertTrue(message.contains("UNDEFINED CASE"), message)
    }

    func testNestedChannelOfChannelIsRejected() throws {
        XCTAssertThrowsError(try compile("""
        program NestedChannel;
        var c: Channel of Channel of Integer;
        begin
        end.
        """))
    }

    func testDirectChannelIndexingIsRejected() throws {
        XCTAssertThrowsError(try compile("""
        program IndexChannel;
        var c: Channel of Integer;
        begin
          c[1] := 4;
        end.
        """))
    }

    func testClockReturnsRealValue() throws {
        let machine = try run("""
        program ClockTest;
        var t: Real;
        begin
          duration(15);
          t := clock;
          writeln(t >= 15.0);
        end.
        """)
        XCTAssertEqual(machine.output, "TRUE\n")
    }

}
