// Created by Amirali Yazdani on 10/16/26.
import XCTest
@testable import MPWinCore

final class MPWinCoreTests: XCTestCase {

    let askForNumbers = """
    program Ask;
    var a, b: Integer;
    begin
      write('a? ');
      read(a);
      write('b? ');
      read(b);
      writeln(a + b);
    end.
    """

    func compile(_ source: String) throws -> CompiledProgram {
        var parser = try Parser(source: source)
        let unit = try parser.parseProgram()
        return try Loader.load(unit)
    }

    func run(_ source: String, input: String? = nil) throws -> Machine {
        let program = try compile(source)
        let machine = Machine(program: program, options: ProgramOptions(timing: .free, input: input))
        machine.start()
        let outcome = machine.run()
        XCTAssertEqual(outcome, .completed, "Outcome: \(outcome)")
        return machine
    }
}
