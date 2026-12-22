// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

extension MPWinCoreTests {

    func testMissingSemicolonBetweenStatementsIsSyntaxError() throws {
        XCTAssertThrowsError(try compile("""
        program MissingSeparator;
        var value: Integer;
        begin
          value := 1
          writeln(value);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("semicolon"), "Unexpected diagnostic: \(error)")
        }
    }

    func testMissingSemicolonAfterVariableDeclarationIsSyntaxError() throws {
        XCTAssertThrowsError(try compile("""
        program MissingVarSemicolon;
        var value: Integer
        begin
          value := 1;
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("semicolon"), "Unexpected diagnostic: \(error)")
        }
    }

    func testMissingSemicolonAfterConstantDeclarationIsSyntaxError() throws {
        XCTAssertThrowsError(try compile("""
        program MissingConstSemicolon;
        const VALUE = 7
        begin
          writeln(VALUE);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("semicolon"), "Unexpected diagnostic: \(error)")
        }
    }

    func testMissingProgramTerminatingPeriodIsSyntaxError() throws {
        XCTAssertThrowsError(try compile("""
        program MissingPeriod;
        begin
          writeln('hello');
        end
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("period"), "Unexpected diagnostic: \(error)")
        }
    }

    func testMissingSeparatorBetweenCaseArmsIsSyntaxError() throws {
        XCTAssertThrowsError(try compile("""
        program MissingCaseSeparator;
        var choice, value: Integer;
        begin
          choice := 1;
          case choice of
            1: value := 10
            2: value := 20;
          end;
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("semicolon"), "Unexpected diagnostic: \(error)")
        }
    }

    func testUnsupportedWithStatementIsRejectedInsteadOfMiscompiled() throws {
        XCTAssertThrowsError(try compile("""
        program UnsupportedWith;
        begin
          with missingRecord do writeln(1);
        end.
        """)) { error in
            XCTAssertTrue(String(describing: error).contains("WITH statements are not supported"))
        }
    }

    func testBlockComment() throws {
        let machine = try run("""
        program Test;
        var x: Integer;
        begin
          (* a comment *)
          x := 9;
          writeln(x);
        end.
        """)
        XCTAssertEqual(machine.output, "9\n")
    }

    func testLexerRejectsUnterminatedLiteralsCommentsAndNonfiniteReals() throws {
        XCTAssertThrowsError(try Lexer.tokenize("'unterminated"))
        XCTAssertThrowsError(try Lexer.tokenize("{ unterminated comment"))
        XCTAssertThrowsError(try Lexer.tokenize("1e999"))
    }
}
