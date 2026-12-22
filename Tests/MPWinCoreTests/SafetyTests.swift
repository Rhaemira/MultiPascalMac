// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testLongConstantLiteralCanBeWrittenWithoutCrashing() throws {
        let machine = try run("""
        program TextConstant;
        const greeting = 'Hello from Multi-Pascal';
        begin
          writeln(greeting);
        end.
        """)
        XCTAssertEqual(machine.output, "Hello from Multi-Pascal\n")
    }

    func testOrdinalCharacterUnderflowIsDiagnosticNotHostOverflow() throws {
        let program = try compile("""
        program InvalidOrdinal;
        var value: Char;
        begin
          value := pred(chr(0));
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertNotEqual(outcome, .completed)
        XCTAssertTrue(String(describing: outcome).contains("Ordinal character is out of range"))
    }

    func testOversizedPointerIndexBecomesDiagnosticBeforeAllocation() throws {
        let program = try compile("""
        program PointerBounds;
        var p: ^Integer;
        begin
          new(p);
          p[1000000] := 9;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertNotEqual(outcome, .completed)
        XCTAssertTrue(String(describing: outcome).contains("Pointer index is outside the supported memory safety limit"))
    }

    func testHugeForallRangeIsRejectedBeforeSpawningProcesses() throws {
        let program = try compile("""
        program HugeForall;
        var i: Integer;
        begin
          forall i := 1 to 9223372036854775807 do writeln(i);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertTrue(String(describing: outcome).contains("safety limit of 10000 simulated processes"),
                      "Unexpected outcome: \(outcome)")
        XCTAssertEqual(machine.processes.count, 1, "Reject the workload before allocating child processes")
    }

    func testForallGroupingCannotExceedIterationCount() throws {
        let program = try compile("""
        program BadGrouping;
        var i: Integer;
        begin
          forall i := 1 to 3 grouping 4 do writeln(i);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertTrue(String(describing: outcome).contains("GROUPING cannot exceed"),
                      "Unexpected outcome: \(outcome)")
        XCTAssertEqual(machine.processes.count, 1)
    }

    func testInvalidHugeArchitectureIsDiagnosticNotIntegerOverflow() throws {
        XCTAssertThrowsError(try compile("""
        program BadArchitecture;
        Architecture Mesh3(999999999999);
        begin
        end.
        """)) { error in
            guard let mpError = error as? MPWinError else {
                return XCTFail("Expected a source diagnostic, got \(error)")
            }
            XCTAssertTrue(mpError.description.contains("parameters must be positive integer values"))
        }
    }

    func testOversizedHypercubeIsRejectedWithoutShiftOverflow() throws {
        XCTAssertThrowsError(try compile("""
        program BadHypercube;
        Architecture Hypercube(99999999);
        begin
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("parameters must be positive integer values"))
        }
    }

    func testOversizedArrayIsRejectedBeforeMemoryAllocation() throws {
        XCTAssertThrowsError(try compile("""
        program HugeArray;
        var data: array[1..32767, 1..32767] of Integer;
        begin
          writeln(1);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("Storage overflow"))
        }
    }

    func testIntegerArithmeticOverflowBecomesRuntimeDiagnostic() throws {
        let program = try compile("""
        program Overflow;
        var x: Integer;
        begin
          x := 9223372036854775807 + 1;
          writeln(x);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertTrue(String(describing: outcome).contains("EXPRESSION EVALUATION OVERFLOW"))
    }

    func testIntegerDivisionOverflowBecomesRuntimeDiagnostic() throws {
        let program = try compile("""
        program DivOverflow;
        var x: Integer;
        begin
          x := ((-9223372036854775807 - 1) div -1);
          writeln(x);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()
        let outcome = machine.run()
        XCTAssertTrue(String(describing: outcome).contains("EXPRESSION EVALUATION OVERFLOW"))
    }

    func testCancellationStopsEndlessLoopInsideFunction() throws {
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
        let token = SimulationCancellation()
        let machine = Machine(program: program, options: ProgramOptions(timing: .free),
                              cancellation: token)
        machine.start()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { token.cancel() }
        XCTAssertEqual(machine.run(), .cancelled)
    }
}
