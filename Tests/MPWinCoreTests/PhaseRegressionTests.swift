import XCTest
@testable import MPWinCore

final class PhaseRegressionTests: XCTestCase {
    private func compile(_ source: String) throws -> CompiledProgram {
        var parser = try Parser(source: source)
        return try Loader.load(parser.parseProgram())
    }

    private func machine(_ source: String, timing: TimingModel = .free,
                         policy: SchedulingPolicy = .roundRobin) throws -> Machine {
        let instance = Machine(program: try compile(source),
                               options: ProgramOptions(timing: timing, policy: policy))
        instance.start()
        return instance
    }

    func testSeqoffSingleStepKeepsProcessScheduled() throws {
        let simulator = try machine("""
        program SeqoffStep;
        var value: Integer;
        begin
          %seqoff;
          value := 1;
          value := value + 1;
          %seqon;
          writeln(value);
        end.
        """)

        XCTAssertEqual(simulator.step(), .stepLimitReached)
        let secondStep = simulator.step()
        XCTAssertNotEqual(secondStep, .completed,
                          "A live process must not be reported completed just because Seqoff prevented requeueing.")
        XCTAssertEqual(simulator.run(), .completed)
        XCTAssertEqual(simulator.output, "2\n")
    }

    func testDurationContributesToParallelElapsedTime() throws {
        let simulator = try machine("""
        program DurationTiming;
        begin
          duration(100);
          writeln(clock);
        end.
        """, timing: TimingModel())

        XCTAssertEqual(simulator.run(), .completed)
        XCTAssertGreaterThanOrEqual(simulator.metrics.parallelTime, 100)
    }


    func testProcessorTimelineKeepsInstructionsAfterDurationWakeup() throws {
        let simulator = try machine("""
        program TimelineDuration;
        begin
          duration(50);
          writeln('awake');
        end.
        """, timing: TimingModel())

        XCTAssertEqual(simulator.run(), .completed)
        let delay = try XCTUnwrap(simulator.processorActivity.first { $0.kind == .delay })
        let afterWake = try XCTUnwrap(simulator.processorActivity.first {
            $0.kind == .instruction && $0.line == 4
        })
        XCTAssertGreaterThanOrEqual(afterWake.startTime, delay.endTime,
                                    "Instructions after a sleep must not overlap the delayed interval on the processor timeline.")
    }

    func testFunctionBodiesContributeToMetricsAndActivity() throws {
        let source = """
        program FunctionMetrics;
        var value, answer: Integer;
        function Increment: Integer;
        begin
          value := value + 1;
          Increment := value;
        end;
        begin
          value := 0;
          answer := Increment() + 1;
          writeln(answer);
        end.
        """
        let simulator = try machine(source, timing: TimingModel())
        XCTAssertEqual(simulator.run(), .completed)
        XCTAssertEqual(simulator.output, "2\n")
        XCTAssertTrue(simulator.metrics.executedStatements >= 5,
                      "Statements inside function bodies must be included in the execution count.")
        XCTAssertTrue(simulator.metrics.sequentialTime > 0)
        XCTAssertTrue(simulator.processorLoad.contains { $0 >= 4 })
        XCTAssertTrue(simulator.processorActivity.contains { $0.kind == .instruction && $0.line == 5 })
    }

    func testSteppingToCompletionMatchesRunOutputAndMetrics() throws {
        let source = """
        program StepParity;
        var i, total: Integer;
        begin
          total := 0;
          for i := 1 to 5 do total := total + i;
          writeln(total);
        end.
        """
        let runMachine = try machine(source, timing: TimingModel())
        XCTAssertEqual(runMachine.run(), .completed)

        let stepMachine = try machine(source, timing: TimingModel())
        var outcome: RunOutcome = .stepLimitReached
        for _ in 0..<1_000 {
            outcome = stepMachine.step()
            if outcome == .completed || outcome.isFailure { break }
        }
        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(stepMachine.output, runMachine.output)
        XCTAssertEqual(stepMachine.metrics.executedStatements, runMachine.metrics.executedStatements)
        XCTAssertEqual(stepMachine.metrics.sequentialTime, runMachine.metrics.sequentialTime)
        XCTAssertEqual(stepMachine.metrics.parallelTime, runMachine.metrics.parallelTime)
        XCTAssertEqual(stepMachine.metrics.switches, runMachine.metrics.switches)
    }


    func testProcessorStatisticsRetainAllConfiguredProcessors() throws {
        let simulator = try machine("""
        program ProcessorStatistics;
        Architecture Shared(4);
        var i: Integer;
        begin
          forall i := 1 to 4 do
            writeln(i);
        end.
        """, timing: TimingModel())

        XCTAssertEqual(simulator.availableProcessors, 4)
        XCTAssertEqual(simulator.processorLoad.count, 4)
        XCTAssertEqual(simulator.processorBusyTime.count, 4)
        XCTAssertEqual(simulator.run(), .completed)
        XCTAssertEqual(Set(simulator.status.map(\.processor)).count, 4,
                       "The workload should exercise all four simulated processors.")
        XCTAssertTrue(simulator.processorLoad.allSatisfy { $0 > 0 })
        XCTAssertTrue(simulator.processorBusyTime.allSatisfy { $0 > 0 })
    }

    func testCommunicationCostDependsOnTopologyHopDistance() throws {
        let body = """
        program LinkDistance;
        var ch: Channel of Integer;
        begin
          fork (@3 Port ch) writeln(ch);
          ch := 42;
          join;
        end.
        """
        func parallelTime(_ topology: String) throws -> Int {
            let source = body.replacingOccurrences(of: "program LinkDistance;",
                                                   with: "program LinkDistance;\nArchitecture \(topology)(4);")
            let simulator = try machine(source, timing: TimingModel())
            XCTAssertEqual(simulator.run(), .completed)
            return simulator.metrics.parallelTime
        }

        XCTAssertGreaterThan(try parallelTime("Line"), try parallelTime("Fullconnect"))
    }

    func testChannelRejectsReadByUnassignedProcess() throws {
        let simulator = try machine("""
        program ChannelReceiver;
        var ch: Channel of Integer;
        begin
          fork (@1 Port ch) writeln(ch);
          ch := 7;
          writeln(ch);
          join;
        end.
        """)
        let outcome = simulator.run()
        guard case .runtimeError(let message) = outcome else {
            return XCTFail("Expected unassigned receiver to be rejected, got \(outcome)")
        }
        XCTAssertTrue(message.localizedCaseInsensitiveContains("receiver") ||
                      message.localizedCaseInsensitiveContains("channel"))
    }

    func testChannelCapacityOverflowIsDiagnosed() throws {
        let simulator = try machine("""
        program ChannelCapacity;
        var ch: Channel of Integer;
        begin
          ch := 1;
          ch := 2;
          ch := 3;
          ch := 4;
        end.
        """)
        let outcome = simulator.run()
        guard case .runtimeError(let message) = outcome else {
            return XCTFail("Expected channel capacity overflow, got \(outcome)")
        }
        XCTAssertTrue(message.localizedCaseInsensitiveContains("CHANNEL BUFFER OVERFLOW"))
    }

    func testShortestJobFirstUsesEstimatedRemainingWork() throws {
        let source = """
        program SchedulingPolicy;
        var i: Integer;
        begin
          fork begin
            for i := 1 to 10 do i := i;
            writeln('long');
          end;
          fork writeln('short');
          join;
          join;
        end.
        """
        var longQuantum = TimingModel()
        longQuantum.contextSwitchLimit = 10_000
        let roundRobin = try machine(source, timing: longQuantum, policy: .roundRobin)
        let sjf = try machine(source, timing: longQuantum, policy: .shortestJobFirst)
        XCTAssertEqual(roundRobin.run(), .completed)
        XCTAssertEqual(sjf.run(), .completed)
        XCTAssertNotEqual(roundRobin.output, sjf.output,
                          "Shortest-job-first must not silently behave as round-robin.")
        XCTAssertTrue(sjf.output.hasPrefix("short"))
    }

    func testSemanticErrorsAreReportedBeforeExecution() throws {
        let invalidPrograms: [(String, String)] = [
            ("""
            program UndefinedName;
            begin
              missing := 1;
            end.
            """, "undefined identifier"),
            ("""
            program WrongArity;
            procedure P(a: Integer; b: Integer);
            begin end;
            begin P(1); end.
            """, "argument count"),
            ("""
            program WrongArgumentType;
            procedure P(a: Integer);
            begin end;
            begin P('x'); end.
            """, "argument type"),
            ("""
            program AssignConstant;
            const LIMIT = 5;
            begin LIMIT := 6; end.
            """, "constant assignment"),
            ("""
            program DuplicateDeclaration;
            var Value: Integer;
            var value: Integer;
            begin end.
            """, "duplicate declaration"),
            ("""
            program ForFunction;
            function F: Integer;
            begin F := 1; end;
            begin F; end.
            """, "function statement shape")
        ]

        for (source, label) in invalidPrograms {
            do {
                _ = try compile(source)
                XCTFail("Expected compile-time diagnostic for \(label)")
            } catch let error as MPWinError {
                XCTAssertEqual(error.location.line > 0, true,
                               "\(label) should carry a source location: \(error)")
                if case .runtime = error {
                    XCTFail("\(label) must be rejected before execution, not at runtime: \(error)")
                }
            }
        }
    }

    func testCaseSubjectFunctionIsEvaluatedExactlyOnce() throws {
        let simulator = try machine("""
        program CaseSubjectOnce;
        var calls: Integer;
        function NextValue: Integer;
        begin
          calls := calls + 1;
          NextValue := 2;
        end;
        begin
          case NextValue of
            1: writeln('one');
            2: writeln('two');
            else writeln('other');
          end;
          writeln(calls);
        end.
        """)
        XCTAssertEqual(simulator.run(), .completed)
        XCTAssertEqual(simulator.output, "two\n1\n")
    }

    func testCRLFDiagnosticLineMatchesSourceLine() throws {
        let source = "program CRLF;\r\nvar value: Integer;\r\nbegin\r\n  value := ;\r\nend.\r\n"
        do {
            _ = try compile(source)
            XCTFail("Expected syntax diagnostic")
        } catch let error as MPWinError {
            XCTAssertEqual(error.location.line, 4)
            XCTAssertGreaterThan(error.location.column, 0)
        }
    }
}
