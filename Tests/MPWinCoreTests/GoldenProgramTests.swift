// Created by Amirali Yazdani on 11/04/26.
import XCTest
@testable import MPWinCore

final class GoldenProgramTests: XCTestCase {
    private struct Sample {
        let name: String
        let inputFile: String?
    }

    private let samples = [
        Sample(name: "BitonicSortParallel", inputFile: nil),
        Sample(name: "Channels", inputFile: nil),
        Sample(name: "HelloParallel", inputFile: nil),
        Sample(name: "MergeSortParallel", inputFile: nil),
        Sample(name: "OddEvenSortParallel", inputFile: nil),
        Sample(name: "ParallelMatrixMultiplication", inputFile: nil),
        Sample(name: "PipelineChannels", inputFile: nil),
        Sample(name: "Processors", inputFile: nil),
        Sample(name: "QuickSortParallel", inputFile: nil),
        Sample(name: "RankSortParallel", inputFile: "RankSortParallel.in"),
        Sample(name: "ReadExample", inputFile: "ReadExample.in"),
        Sample(name: "ShearSortParallel", inputFile: nil),
        Sample(name: "WorkerPoolChannels", inputFile: nil),
        Sample(name: "WorkerPoolDynamic", inputFile: nil)
    ]

    func testEveryBundledSampleMatchesGoldenOutput() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MPWinCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repository root
        let samplesDirectory = repositoryRoot.appendingPathComponent("Samples", isDirectory: true)
        let goldenDirectory = repositoryRoot.appendingPathComponent("Tests/Golden", isDirectory: true)

        for sample in samples {
            let sourceURL = samplesDirectory.appendingPathComponent("\(sample.name).mpf")
            let sourceData = try Data(contentsOf: sourceURL)
            let source = try XCTUnwrap(String(data: sourceData, encoding: .utf8))
            var parser = try Parser(source: source)
            let unit = try parser.parseProgram()
            let program = try Loader.load(unit)

            let input: String?
            if let inputFile = sample.inputFile {
                let inputURL = samplesDirectory.appendingPathComponent(inputFile)
                input = try String(contentsOf: inputURL, encoding: .utf8)
            } else {
                input = nil
            }

            let machine = Machine(program: program, options: ProgramOptions(input: input))
            machine.start()
            XCTAssertEqual(machine.run(), .completed, "\(sample.name) did not complete")

            let expectedURL = goldenDirectory.appendingPathComponent("\(sample.name).txt")
            let expected = try String(contentsOf: expectedURL, encoding: .utf8)
            XCTAssertEqual(machine.output, expected, "Golden output changed for \(sample.name)")
        }
    }
}
