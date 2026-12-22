// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testExecutableLinesAreDerivedFromCompiledSourceMap() throws {
        let program = try compile("""
        program BreakpointCheck;
        Architecture Shared(2);
        var x, y: Integer;
        begin
          x := 10;
          y := x + 5;
          x := y * 2;
          writeln('Final x = ', x);
          writeln('Final y = ', y);
        end.
        """)

        XCTAssertTrue(program.executableLines.contains(5), "First assignment should be executable")
        XCTAssertTrue(program.executableLines.contains(6), "Second assignment should be executable")
        XCTAssertTrue(program.executableLines.contains(7), "Third assignment should be executable")
        XCTAssertTrue(program.executableLines.contains(8), "Writeln should be executable")
        XCTAssertTrue(program.executableLines.contains(9), "Writeln should be executable")
        XCTAssertFalse(program.executableLines.contains(1), "Program header is not executable")
        XCTAssertFalse(program.executableLines.contains(2), "Architecture declaration is not executable")
        XCTAssertFalse(program.executableLines.contains(3), "Variable declaration is not executable")
        XCTAssertFalse(program.executableLines.isEmpty, "Compiled programs must expose breakpointable lines")
    }

    func testDebuggerVariableSnapshotAndSafeWatchExpressions() throws {
        let program = try compile("""
        program DebuggerSnapshot;
        var globalValue: Integer;
        procedure Worker;
        var localValue: Integer;
        begin
          localValue := globalValue + 1;
          writeln(localValue);
        end;
        begin
          globalValue := 41;
          Worker;
          writeln(globalValue);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [7]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 7))
        let processID = try XCTUnwrap(machine.stoppedAtProcessID)
        let variables = machine.debugVariables(for: processID)
        XCTAssertTrue(variables.contains { $0.name.lowercased() == "globalvalue" && $0.value == "41" })
        XCTAssertTrue(variables.contains { $0.name.lowercased() == "localvalue" && $0.value == "42" })

        let watch = machine.evaluateWatchExpression("globalValue + localValue", for: processID)
        XCTAssertEqual(watch.value, "83")
        XCTAssertNil(watch.error)

        let unsafeWatch = machine.evaluateWatchExpression("writeln(globalValue)", for: processID)
        XCTAssertNotNil(unsafeWatch.error)
        XCTAssertEqual(machine.output, "")
    }

    func testDebuggerChannelSnapshotShowsQueueAndReceiverWithoutConsuming() throws {
        let program = try compile("""
        program ChannelWatch;
        var channelValue: Channel of Integer;
            marker: Integer;
        begin
          fork (@1 Port channelValue) writeln(channelValue);
          channelValue := 42;
          marker := 1;
          writeln(marker);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [7]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 7))
        let channel = try XCTUnwrap(machine.debugChannelStates(for: 0).first)
        XCTAssertEqual(channel.name.lowercased(), "channelvalue")
        XCTAssertEqual(channel.queuedValues, 1)
        XCTAssertEqual(channel.capacity, 3)
        XCTAssertEqual(channel.receiverProcessID, 1)
        XCTAssertEqual(machine.output, "")
    }

    func testStepOverExecutesRoutineCallAndStopsAtNextCallerStatement() throws {
        let program = try compile("""
        program StepOver;
        var value: Integer;
        procedure Work;
        begin
          value := value + 1;
        end;
        begin
          value := 0;
          Work;
          writeln(value);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.start()

        XCTAssertEqual(machine.step(), .stepLimitReached)
        XCTAssertEqual(machine.status.first?.lineNumber, 9)
        let overOutcome = machine.stepOver(processID: 0)
        XCTAssertEqual(overOutcome, .stepLimitReached)
        XCTAssertEqual(machine.status.first?.lineNumber, 10)
        XCTAssertEqual(machine.stoppedAtLine, 10)
        XCTAssertEqual(machine.stoppedAtProcessID, 0)
        XCTAssertEqual(machine.output, "")
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "1\n")
    }

    func testProcessorActivityTraceCapturesInstructionAndSwitchOverhead() throws {
        let program = try compile("""
        program ActivityTrace;
        Architecture Shared(2);
        var i, value: Integer;
        begin
          forall i := 1 to 4 do value := i * 2;
          writeln(value);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions())
        machine.start()
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertFalse(machine.processorActivity.isEmpty)
        XCTAssertTrue(machine.processorActivity.contains { $0.kind == .instruction && $0.line > 0 })
        XCTAssertTrue(machine.processorActivity.contains { $0.kind == .contextSwitch && $0.duration > 0 })
        XCTAssertTrue(machine.processorActivity.allSatisfy { $0.processor >= 0 && $0.processor < machine.availableProcessors })
        for event in machine.processorActivity {
            XCTAssertLessThanOrEqual(event.endTime, machine.processorBusyTime[event.processor])
        }
        XCTAssertEqual(machine.metrics.parallelTime, machine.processorBusyTime.max() ?? 0)
    }

    func testRunOutcomesOnlyAllowContinueFromDebuggerPause() {
        XCTAssertTrue(RunOutcome.breakpoint(line: 12).canResumeExecution)
        XCTAssertTrue(RunOutcome.stepLimitReached.canResumeExecution)
        XCTAssertFalse(RunOutcome.completed.canResumeExecution)
        XCTAssertFalse(RunOutcome.runtimeError("bad input").canResumeExecution)
        XCTAssertFalse(RunOutcome.timeLimitExceeded.canResumeExecution)
        XCTAssertFalse(RunOutcome.deadlock.canResumeExecution)
        XCTAssertFalse(RunOutcome.cancelled.canResumeExecution)
    }

    func testBreakpointContinue() throws {
        let program = try compile("""
        program Test;
        var x: Integer;
        begin
          x := 1;
          x := 2;
          writeln(x);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [5]
        machine.start()
        XCTAssertEqual(machine.run(), .breakpoint(line: 5))
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "2\n")
    }

    func testContinueSkipsRemainingGeneratedInstructionsOnPausedSourceLine() throws {
        let program = try compile("""
        program BreakpointForLoop;
        var i: Integer;
        begin
          for i := 1 to 3 do writeln(i);
          writeln('done');
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [4]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        // FOR is lowered into several instructions, all mapped to line 4. Continue
        // must not immediately stop on the next generated instruction from that line.
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "1\n2\n3\ndone\n")
    }

    func testContinueRehitsLoopBreakpointAfterExecutionLeavesAndReturnsToLine() throws {
        let program = try compile("""
        program BreakpointLoop;
        var i: Integer;
        begin
          for i := 1 to 3 do
          begin
            writeln(i);
          end;
          writeln('done');
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [4]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "1\n")
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "1\n2\n")
        // The loop condition is evaluated once more to discover that iteration 4
        // does not run; that is another legitimate visit to the FOR source line.
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "1\n2\n3\n")
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "1\n2\n3\ndone\n")
    }

    func testStepAtBreakpointCanBeFollowedByContinueWithoutDuplicateStop() throws {
        let program = try compile("""
        program StepThenContinue;
        var i: Integer;
        begin
          for i := 1 to 2 do
          begin
            writeln(i);
          end;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [4]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.step(), .stepLimitReached)
        XCTAssertEqual(machine.output, "")
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "1\n")
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "1\n2\n")
        XCTAssertEqual(machine.run(), .completed)
    }

    func testForallHeaderBreakpointDoesNotRepeatForSyntheticChildEndInstructions() throws {
        let program = try compile("""
        program ParallelExample;
        Architecture Shared(4);
        var a: array[1..8] of Integer;
        var i: Integer;
        begin
          forall i := 1 to 8 do
            a[i] := i * i;
          writeln(a[1], ' ', a[8]);
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [6]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 6))
        XCTAssertEqual(machine.run(), .completed,
                       "Continue should not stop on each child's synthetic spawnEnd mapped to FORALL line 6")
        XCTAssertEqual(machine.output, "1 64\n")
    }

    func testForkHeaderBreakpointDoesNotRepeatForSyntheticChildEndInstructions() throws {
        let program = try compile("""
        program ForkBreakpoint;
        begin
          fork begin
            writeln('child');
          end;
          writeln('parent');
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [3]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 3))
        XCTAssertEqual(machine.run(), .completed,
                       "Continue should not stop on the forked child's synthetic spawnEnd mapped to line 3")
        XCTAssertTrue(machine.output.contains("child\n"))
        XCTAssertTrue(machine.output.contains("parent\n"))
    }

    func testContinueAdvancesThroughMultipleBreakpointLines() throws {
        let program = try compile("""
        program MultipleBreakpoints;
        begin
          writeln('first');
          writeln('second');
          writeln('third');
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free))
        machine.breakpoints = [3, 4]
        machine.start()

        XCTAssertEqual(machine.run(), .breakpoint(line: 3))
        XCTAssertEqual(machine.output, "")
        XCTAssertEqual(machine.run(), .breakpoint(line: 4))
        XCTAssertEqual(machine.output, "first\n")
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "first\nsecond\nthird\n")
    }
}
