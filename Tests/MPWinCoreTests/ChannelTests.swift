// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testChannel() throws {
        let machine = try run("""
        program Test;
        var c: Channel of Integer;
        var x: Integer;
        begin
          fork c := 7;
          x := c;
          writeln(x);
          join;
        end.
        """)
        XCTAssertEqual(machine.output, "7\n")
    }

    func testSequentialChannel() throws {
        let machine = try run("""
        program Test;
        var c: Channel of Integer;
        var x: Integer;
        begin
          c := 7;
          x := c;
          writeln(x);
        end.
        """)
        XCTAssertEqual(machine.output, "7\n")
    }

    func testChannelQuestion() throws {
        let machine = try run("""
        program Test;
        var c: Channel of Integer;
        begin
          c := 7;
          if c? then writeln(1) else writeln(0);
        end.
        """)
        XCTAssertEqual(machine.output, "1\n")
    }

    func testExplicitProcessorAndPortPrefix() throws {
        let machine = try run("""
        program Test;
        var c: Channel of Integer;
        begin
          fork (@3 Port c) writeln(c);
          c := 9;
          join;
        end.
        """)
        XCTAssertEqual(machine.output, "9\n")
        XCTAssertTrue(machine.processes.count >= 2)
        XCTAssertEqual(machine.processes[1].processor, 3)
    }

    func testProcedureLocalChannel() throws {
        let machine = try run("""
        program Test;
        procedure P;
        var c: Channel of Integer;
            v: Integer;
        begin
          fork c := 41;
          v := c;
          writeln(v + 1);
        end;
        begin
          P;
        end.
        """)
        XCTAssertEqual(machine.output, "42\n")
    }

    func testChannelReadIsNotRepeatedWhenStatementRetries() throws {
        // Values arrive one at a time, so each statement blocks after its first read.
        for expression in ["Add(c, Take(0))", "c + Take(0)", "c + c"] {
            let machine = try run("""
            program Test;
            var c: Channel of Integer;
            function Take(k: Integer): Integer;
            begin
              Take := c + k;
            end;
            function Add(a, b: Integer): Integer;
            begin
              Add := a + b;
            end;
            var y: Integer;
            begin
              fork begin duration(50); c := 1; duration(50); c := 2 end;
              y := \(expression);
              writeln(y);
            end.
            """)
            XCTAssertEqual(machine.output, "3\n", expression)
        }
    }

    func testArrayOfChannelsReadAndWrite() throws {
        let machine = try run("""
        program Pipeline;
        Architecture Shared(4);
        var PipeValue: array[0..3] of Channel of Integer;
        var tokenValue: Integer;
        var p: Integer;
        begin
          p := 2;
          fork PipeValue[p - 1] := 42;
          join;
          tokenValue := PipeValue[p - 1];
          writeln(tokenValue);
        end.
        """)
        XCTAssertEqual(machine.output, "42\n")
    }

    func testArrayOfChannelsQuestionOperator() throws {
        let machine = try run("""
        program PipeQuestion;
        Architecture Shared(4);
        var PipeValue: array[0..3] of Channel of Integer;
        var p: Integer;
        begin
          p := 2;
          if PipeValue[p - 1]? then writeln(1) else writeln(0);
          PipeValue[p - 1] := 99;
          if PipeValue[p - 1]? then writeln(1) else writeln(0);
        end.
        """)
        XCTAssertEqual(machine.output, "0\n1\n")
    }

    func testRecordChannelField() throws {
        let machine = try run("""
        program RecordChannel;
        Architecture Shared(2);
        type Box = record
          c: Channel of Integer;
        end;
        var b: Box;
        var token: Integer;
        begin
          fork b.c := 100;
          join;
          token := b.c;
          writeln(token);
        end.
        """)
        XCTAssertEqual(machine.output, "100\n")
    }

    func testPortBindingForWholeArrayOfChannels() throws {
        let machine = try run("""
        program PortArray;
        Architecture Line(2);
        var ch: array [1..2] of Channel of Integer;
            a, b: Integer;
        begin
          fork (@1) (Port ch) begin
            a := ch[1];
            b := ch[2];
          end;
          ch[1] := 11;
          ch[2] := 22;
          join;
          writeln(a, ' ', b);
        end.
        """)
        XCTAssertEqual(machine.output, "11 22\n")
    }

    func testArrayOfChannelsElementsUseDistinctBuffers() throws {
        let machine = try run("""
        program DistinctChannels;
        var ch: array [1..2] of Channel of Integer;
            x, y: Integer;
        begin
          ch[1] := 10;
          ch[2] := 20;
          x := ch[1];
          y := ch[2];
          writeln(x, ' ', y);
        end.
        """)
        XCTAssertEqual(machine.output, "10 20\n")
    }

    func testStandaloneProcessorPlacementStatement() throws {
        let machine = try run("""
        program StandalonePlacement;
        Architecture Shared(4);
        begin
          (@2) writeln('at ', %self);
        end.
        """)
        XCTAssertEqual(machine.output, "at 2\n")
    }

    func testRankSortPipelineChannelArrayAndPortBinding() throws {
        let program = try compile("""
        program RankSortPipelineTest;
        Architecture Shared(10);
        const MAXN = 10;
        type ChannelArray = array[0..MAXN] of Channel of Integer;
        var A, Sorted: array[1..MAXN] of Integer;
            PipeValue, PipeSource, PipeRank: ChannelArray;
            N, i: Integer;

        function ComesBefore(v1, idx1, v2, idx2: Integer): Boolean;
        begin
          ComesBefore := (v1 < v2) or ((v1 = v2) and (idx1 < idx2));
        end;

        procedure ProcessElement(p: Integer);
        var ownValue, localRank, k, tokenValue, tokenSource, tokenRank: Integer;
        begin
          ownValue := A[p];
          localRank := 1;
          for k := 1 to p - 1 do
          begin
            tokenValue := PipeValue[p - 1];
            tokenSource := PipeSource[p - 1];
            tokenRank := PipeRank[p - 1];
            if ComesBefore(tokenValue, tokenSource, ownValue, p) then
              localRank := localRank + 1;
            if ComesBefore(ownValue, p, tokenValue, tokenSource) then
              tokenRank := tokenRank + 1;
            if p < N then
            begin
              PipeValue[p] := tokenValue;
              PipeSource[p] := tokenSource;
              PipeRank[p] := tokenRank;
            end
            else
              Sorted[tokenRank] := tokenValue;
          end;
          if p < N then
          begin
            PipeValue[p] := ownValue;
            PipeSource[p] := p;
            PipeRank[p] := localRank;
          end
          else
            Sorted[localRank] := ownValue;
        end;

        begin
          ReadLn(N);
          for i := 1 to N do Read(A[i]);
          forall i := 1 to N do
            (@(i - 1) Port PipeValue[i - 1]; PipeSource[i - 1]; PipeRank[i - 1])
              ProcessElement(i);
          for i := 1 to N do
          begin
            Write(Sorted[i]);
            if i < N then Write(' ');
          end;
          WriteLn;
        end.
        """)
        let machine = Machine(program: program, options: ProgramOptions(input: "5\n7 3 7 1 5\n"))
        machine.start()
        XCTAssertEqual(machine.run(), .completed)
        XCTAssertEqual(machine.output, "1 3 5 7 7\n")
    }
}
