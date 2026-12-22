// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testForallSynchronizesWithoutJoin() throws {
        let machine = try run("""
        program Test;
        var a: array [1..4] of Integer;
        var i: Integer;
        begin
          forall i := 1 to 4 do a[i] := i * 10;
          writeln(a[1], ' ', a[4]);
        end.
        """)
        XCTAssertEqual(machine.output, "10 40\n")
    }

    func testGroupedForall() throws {
        let machine = try run("""
        program Test;
        var a: array [1..6] of Integer;
        var i: Integer;
        begin
          forall i := 1 to 6 grouping 2 do a[i] := i * 10;
          writeln(a[1], ' ', a[6]);
        end.
        """)
        XCTAssertEqual(machine.output, "10 60\n")
        XCTAssertEqual(Set(machine.status.map(\.processor)), [0, 1, 2, 3])
    }

    func testForallProcessorExpressionUsesIndex() throws {
        let machine = try run("""
        program Test;
        Architecture Shared(4);
        var a: array [0..3] of Integer;
        var i: Integer;
        begin
          forall i := 0 to 3 do (@i) a[i] := %self;
          writeln(a[0], ' ', a[3]);
        end.
        """)
        XCTAssertEqual(machine.output, "0 3\n")
        XCTAssertEqual(machine.processes.filter { $0.id > 0 }.map(\.processor).sorted(), [0, 1, 2, 3])
    }

    func testMultidimensionalMatrixMultiplicationInsideForall() throws {
        let machine = try run("""
        program Matrix;
        Architecture Shared(4);
        const N = 4;
        type Matrix = array[1..N,1..N] of Integer;
        var A, B, C: Matrix;
        var i, j, k: Integer;
        begin
          for i := 1 to N do
            for j := 1 to N do
            begin
              A[i,j] := i + j;
              B[i,j] := i - j;
            end;
          forall i := 1 to N do
          begin
            for j := 1 to N do
            begin
              C[i,j] := 0;
              for k := 1 to N do
                C[i,j] := C[i,j] + A[i,k] * B[k,j];
            end;
          end;
          for i := 1 to N do
            for j := 1 to N do
              ;
          writeln(C[1,1], ' ', C[4,4]);
        end.
        """)
        XCTAssertEqual(machine.output, "26 -34\n")
    }

    func testForallGroupingExecutesEveryIndex() throws {
        let machine = try run("""
        program GroupDemo;
        Architecture Shared(4);
        var i, total: Integer;
        begin
          total := 0;
          forall i := 1 to 5 grouping 2 do total := total + i;
          writeln(total);
        end.
        """)
        XCTAssertEqual(machine.output, "15\n")
    }

    func testForallNearIntegerLimitDoesNotOverflowGroupedContinuation() throws {
        let machine = try run("""
        program ForallIntLimit;
        var i: Integer;
        begin
          forall i := 9223372036854775806 to 9223372036854775807 grouping 2 do
            writeln(i);
        end.
        """)
        XCTAssertEqual(machine.output, "9223372036854775806\n9223372036854775807\n")
    }

    func testForallChildWritesThroughVarParameterToCallersLocal() throws {
        let machine = try run("""
        program Test;
        type Arr = array [1..3] of Integer;
        procedure Fill(var A: Arr);
        var i: Integer;
        begin
          forall i := 1 to 3 do A[i] := i * 10;
        end;
        procedure Outer;
        var local: Arr;
        begin
          Fill(local);
          writeln(local[1], ' ', local[2], ' ', local[3]);
        end;
        begin
          Outer;
        end.
        """)
        XCTAssertEqual(machine.output, "10 20 30\n")
    }

    func testJoinMatchesOneForkChildAtATime() throws {
        let machine = try run("""
        program JoinOneByOne;
        Architecture Shared(4);
        var slowDone, fastDone: Integer;
        procedure Slow;
        begin
          duration(200);
          slowDone := 1;
        end;
        procedure Fast;
        begin
          duration(10);
          fastDone := 1;
        end;
        begin
          slowDone := 0;
          fastDone := 0;
          fork (@1) Slow;
          fork (@2) Fast;
          join;
          writeln('first ', fastDone, ' ', slowDone);
          join;
          writeln('second ', fastDone, ' ', slowDone);
        end.
        """)
        XCTAssertEqual(machine.output, "first 1 0\nsecond 1 1\n")
    }

    func testExtraJoinDeadlocks() throws {
        let program = try compile("""
        program ExtraJoin;
        begin
          fork writeln('child');
          join;
          join;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        XCTAssertEqual(machine.run(), .deadlock)
    }

    func testJoinAfterForallWithoutForkDeadlocks() throws {
        let program = try compile("""
        program ForallThenJoin;
        var i, s: Integer;
        begin
          s := 0;
          forall i := 1 to 2 do s := s + i;
          join;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        XCTAssertEqual(machine.run(), .deadlock)
    }

    func testForkProcedureEvaluatesParametersAtForkTime() throws {
        let machine = try run("""
        program ForkParams;
        Architecture Shared(4);
        var results: array [1..4] of Integer;
        var i: Integer;
        procedure Worker(id: Integer);
        begin
          duration(20);
          results[id] := id * 10;
        end;
        begin
          for i := 1 to 4 do
            fork Worker(i);
          for i := 1 to 4 do
            join;
          writeln(results[1], ' ', results[2], ' ', results[3], ' ', results[4]);
        end.
        """)
        XCTAssertEqual(machine.output, "10 20 30 40\n")
    }

    func testForallSupportsCharAndBooleanIndices() throws {
        let machine = try run("""
        program OrdinalForall;
        Architecture Shared(4);
        var letters: array ['a'..'c'] of Integer;
            flags: array [FALSE..TRUE] of Integer;
            ch: Char;
            b: Boolean;
        begin
          forall ch := 'a' to 'c' do letters[ch] := ord(ch);
          forall b := FALSE to TRUE do
            if b then flags[b] := 2 else flags[b] := 1;
          writeln(letters['a'], ' ', letters['c'], ' ', flags[FALSE], ' ', flags[TRUE]);
        end.
        """)
        XCTAssertEqual(machine.output, "97 99 1 2\n")
    }

    func testForallDistributesLoadAcrossProcessors() throws {
        let machine = try run("""
        program BalancedLoad;
        Architecture Shared(4);
        var owner: array [1..8] of Integer;
            counts: array [0..3] of Integer;
            i: Integer;
        begin
          forall i := 1 to 8 do
          begin
            duration(50);
            owner[i] := %self;
          end;
          for i := 0 to 3 do counts[i] := 0;
          for i := 1 to 8 do counts[owner[i]] := counts[owner[i]] + 1;
          writeln(counts[0], ' ', counts[1], ' ', counts[2], ' ', counts[3]);
        end.
        """)
        XCTAssertEqual(machine.output, "2 2 2 2\n")
    }

    func testSpinlockRejectedInMulticomputer() throws {
        let program = try compile("""
        program SpinlockMulticomputer;
        Architecture Line(2);
        var s: Spinlock;
        begin
          lock(s);
          unlock(s);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        guard case .runtimeError(let message) = machine.run() else {
            return XCTFail("Spinlock on multicomputer must fail")
        }
        XCTAssertTrue(message.contains("SPINLOCK"), message)
    }
}
