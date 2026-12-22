// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testDurationAndClock() throws {
        let machine = try run("""
        program Test;
        begin
          duration(4);
          writeln(clock);
        end.
        """)
        XCTAssertEqual(machine.output, "4\n")
    }

    func testTimeLimitAndInvalidProcessor() throws {
        let program = try compile("""
        program Test;
        begin
          duration(20);
          writeln(1);
        end.
        """)
        let limited = Machine(program: program, options: ProgramOptions(timing: .free, timeLimit: 1))
        limited.start()
        XCTAssertEqual(limited.run(), .timeLimitExceeded)

        let invalidProgram = try compile("""
        program Test;
        Architecture Shared(2);
        begin
          fork (@5) writeln(1);
          join;
        end.
        """)
        let invalid = Machine(program: invalidProgram, options: ProgramOptions(timing: .free))
        invalid.start()
        XCTAssertEqual(invalid.run(), .runtimeError("Runtime error: INVALID PROCESSOR NUMBER"))
    }

    func testParallelElapsedTimeUsesProcessorConcurrency() throws {
        let program = try compile("""
        program Test;
        Architecture Shared(4);
        const N = 8;
        type ArrType = array[1..N] of Integer;
        var A, Sorted: ArrType;
        var rank: array[1..N] of Integer;
        var i, j: Integer;
        begin
          A[1] := 5; A[2] := 2; A[3] := 8; A[4] := 1;
          A[5] := 9; A[6] := 3; A[7] := 7; A[8] := 4;
          forall i := 1 to N do
          begin
            rank[i] := 1;
            for j := 1 to N do
              if (A[j] < A[i]) or ((A[j] = A[i]) and (j < i)) then
                rank[i] := rank[i] + 1;
          end;
          forall i := 1 to N do Sorted[rank[i]] := A[i];
          for i := 1 to N do Write(Sorted[i], ' ');
          WriteLn;
        end.
        """)
        let machine = Machine(program: program)
        machine.start()
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "1 2 3 4 5 7 8 9 \n")
        XCTAssertGreaterThan(machine.metrics.sequentialTime, machine.metrics.parallelTime)
        XCTAssertGreaterThan(Double(machine.metrics.sequentialTime) / Double(max(1, machine.metrics.parallelTime)), 1.0)
    }

    func testTopologies() throws {
        let cases: [(String, Int)] = [
            ("Shared(4)", 4), ("Line(4)", 4), ("Ring(4)", 4),
            ("Mesh2(2)", 4), ("Torus(2)", 4), ("Mesh3(2)", 8),
            ("Hypercube(3)", 8), ("Bus(4)", 4), ("Star(2)", 4),
            ("Fullconnect(4)", 4)
        ]
        for (architecture, expected) in cases {
            let program = try compile("""
            program Test;
            Architecture \(architecture);
            begin
            end.
            """)
            XCTAssertEqual(program.architecture.topology.processorCount(parameter: program.architecture.parameter), expected)
        }
    }

    func testTimeLimitStopsEndlessLoopInsideFunction() throws {
        let program = try compile("""
        program Test;
        function Spin(start: Integer): Integer;
        var i: Integer;
        begin
          i := start;
          while true do i := i + 1;
          Spin := i;
        end;
        var x: Integer;
        begin
          x := Spin(0);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timeLimit: 1_000))
        machine.start()
        XCTAssertEqual(machine.run(), .timeLimitExceeded)
    }

    func testSeqtimeReflectsProgramSequentialTimeAndExcludesSeqoff() throws {
        let program = try compile("""
        program SeqtimeCheck;
        Architecture Shared(4);
        var a: array[1..4] of Integer;
            i, beforeForall, afterForall, duringSeqoff, afterSeqoff: Integer;
        begin
          beforeForall := seqtime;
          forall i := 1 to 4 do a[i] := i * 2;
          afterForall := seqtime;
          %seqoff;
          duringSeqoff := seqtime;
          a[1] := a[1] + 1;
          afterSeqoff := seqtime;
          %seqon;
          writeln(afterForall > beforeForall, ' ', afterSeqoff = duringSeqoff);
        end.
        """)
        let machine = Machine(program: program)
        machine.start()
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "TRUE TRUE\n")
    }
}
