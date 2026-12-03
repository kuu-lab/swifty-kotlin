import Foundation

struct TestInheritanceOutcome {
    let kept: Bool
    let removeIDs: [Int]
    let annotations: UInt64
}

extension LeanParser {
    private typealias TestInheritancePlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let testInheritanceEntry = featureSymbol("kswiftk_lean_parser_test_inheritance", as: TestInheritancePlan.self)

    /// Runs the Lean test inheritance application step.
    static func testInheritance(_ input: [UInt64]) -> TestInheritanceOutcome?? {
        guard let call = testInheritanceEntry, input.count >= 10 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count + 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 2, count <= output.count else { return nil }
        let kept = output[0] == 1
        let removeCount = Int(output[1])
        guard count == 3 + removeCount else { return nil }
        let removeIDs = (0 ..< removeCount).map { Int(output[2 + $0]) }
        return .some(TestInheritanceOutcome(kept: kept, removeIDs: removeIDs, annotations: output[2 + removeCount]))
    }
}
