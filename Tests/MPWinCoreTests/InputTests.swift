// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testReadInput() throws {
        let machine = try run("""
        program Test;
        var x: Integer;
        begin
          readln(x);
          writeln(x * 2);
        end.
        """, input: "21\n")
        XCTAssertEqual(machine.output, "42\n")
    }

    func testInputRequiredFlag() throws {
        let program = try compile("""
        program NeedsInput;
        var x: Integer;
        begin
          readln(x);
          writeln(x);
        end.
        """)
        XCTAssertTrue(program.requiresInput)
    }

    func testReadAndReadlnAcrossLines() throws {
        let readln = try run("""
        program Test;
        var x, y: Integer;
        begin
          readln(x);
          readln(y);
          writeln(x, ' ', y);
        end.
        """, input: "5\n7\n")
        XCTAssertEqual(readln.output, "5 7\n")

        let read = try run("""
        program Test;
        var x, y: Integer;
        begin
          read(x);
          read(y);
          writeln(x, ' ', y);
        end.
        """, input: "5\n7\n")
        XCTAssertEqual(read.output, "5 7\n")
    }

    func testEofLoopStopsAfterLastLine() throws {
        let source = """
        program Test;
        var x, total, count: Integer;
        begin
          total := 0;
          count := 0;
          while not eof do
          begin
            readln(x);
            total := total + x;
            count := count + 1;
          end;
          writeln(count, ' ', total);
        end.
        """
        XCTAssertEqual(try run(source, input: "5\n7\n").output, "2 12\n")
        XCTAssertEqual(try run(source, input: "5\r\n7").output, "2 12\n")
    }

    func testReadCharacterAtEndOfLineYieldsBlank() throws {
        let machine = try run("""
        program Test;
        var a, b, c: Char;
        begin
          read(a);
          read(b);
          read(c);
          writeln(a, b, c);
        end.
        """, input: "x\ny\n")
        XCTAssertEqual(machine.output, "x y\n")
    }

    func testFunctionThatBlocksIsNotCalledAgainOnRetry() throws {
        // Each Take blocks until the forked writer sends a value. Before the fix the
        // retried statement called Take(10) again, which consumed the second value and
        // left Take(20) waiting forever.
        let machine = try run("""
        program Test;
        shared calls: Integer;
        var c: Channel of Integer;
        function Take(k: Integer): Integer;
        begin
          calls := calls + 1;
          Take := c + k;
        end;
        var x: Integer;
        begin
          fork begin duration(50); c := 1; c := 2 end;
          x := Take(10) + Take(20);
          writeln(x, ' ', calls);
        end.
        """)
        XCTAssertEqual(machine.output, "33 2\n")
    }

    func testNestedAndArgumentCallsAreReplayedAfterBlocking() throws {
        let machine = try run("""
        program Test;
        shared calls: Integer;
        var c: Channel of Integer;
        function Take(k: Integer): Integer;
        begin
          calls := calls + 1;
          Take := c + k;
        end;
        function Outer(k: Integer): Integer;
        begin
          calls := calls + 100;
          Outer := Take(k) * 2;
        end;
        function Add(a, b: Integer): Integer;
        begin
          calls := calls + 1000;
          Add := a + b;
        end;
        var x, y: Integer;
        begin
          fork begin duration(50); c := 1; duration(50); c := 2; duration(50); c := 3 end;
          x := Outer(10);
          y := Add(Take(0), c);
          writeln(x, ' ', y, ' ', calls);
        end.
        """)
        XCTAssertEqual(machine.output, "22 5 1102\n")
    }

    func testWriteThatBlocksPrintsEachItemOnce() throws {
        let machine = try run("""
        program Test;
        var c: Channel of Integer;
        begin
          fork begin duration(50); c := 7 end;
          writeln('value: ', c);
        end.
        """)
        XCTAssertEqual(machine.output, "value: 7\n")
    }

    func testStarvationIsFlaggedSoTheAppCanAskForMoreInput() throws {
        let program = try compile(askForNumbers)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free, input: ""))
        machine.start()
        guard case .runtimeError = machine.run() else { return XCTFail("Expected a runtime error") }
        XCTAssertTrue(machine.starvedForInput)
        XCTAssertEqual(machine.output, "a? ")
    }

    func testRerunningWithAppendedInputReplaysTheSameOutput() throws {
        let program = try compile(askForNumbers)
        var typed = ""
        var last: Machine?
        for line in ["20", "22"] {
            typed += line + "\n"
            let machine = Machine(program: program, options: ProgramOptions(timing: .free, input: typed))
            machine.start()
            _ = machine.run()
            last = machine
        }
        XCTAssertEqual(last?.output, "a? b? 42\n")
        XCTAssertEqual(last?.starvedForInput, false)
    }

    func testBadInputIsNotMistakenForStarvation() throws {
        let program = try compile(askForNumbers)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free, input: "abc\n"))
        machine.start()
        guard case .runtimeError = machine.run() else { return XCTFail("Expected a runtime error") }
        XCTAssertFalse(machine.starvedForInput)
    }

    func testInteractiveReplaySkipsEarlierBreakpointsAndKeepsLaterBreakpoints() throws {
        let program = try compile(askForNumbers)
        let original = Machine(program: program, options: ProgramOptions(timing: .free, input: ""))
        original.breakpoints = [4, 8]
        original.start()
        XCTAssertEqual(original.run(), .breakpoint(line: 4))
        guard case .runtimeError = original.run() else {
            return XCTFail("Expected the second run to exhaust input")
        }
        XCTAssertTrue(original.starvedForInput)
        let checkpoint = try XCTUnwrap(original.inputStarvationCheckpoint)

        let replay = Machine(program: program, options: ProgramOptions(timing: .free, input: "20\n22\n"))
        replay.breakpoints = [4, 8]
        replay.breakpointReplayCheckpoint = checkpoint
        replay.start()

        // The earlier breakpoint is skipped during replay, but a later breakpoint is kept.
        XCTAssertEqual(replay.run(), .breakpoint(line: 8))
        XCTAssertEqual(replay.output, "a? b? ")
        XCTAssertEqual(replay.run(), .completed)
        XCTAssertEqual(replay.output, "a? b? 42\n")
    }


    func testRealReadAcceptsExponentNotation() throws {
        let machine = try run("""
        program ExponentInput;
        var value: Real;
        begin
          read(value);
          writeln(value);
        end.
        """, input: "1.25e2\n")
        XCTAssertEqual(machine.output, "125\n")
    }

    func testIntegerReadOfRealTokenProducesClearDiagnostic() throws {
        let program = try compile("""
        program IntegerInput;
        var value: Integer;
        begin
          read(value);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free, input: "3.5\n"))
        machine.start()
        guard case .runtimeError(let message) = machine.run() else {
            return XCTFail("Expected an integer input diagnostic")
        }
        XCTAssertTrue(message.contains("Invalid integer input: 3.5"), message)
    }

}
