import Foundation

extension LeanParser {
    private typealias ExceptionGuardPlan = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let exceptionGuardPlanEntry = featureSymbol(
        "kswiftk_lean_parser_exception_guard", as: ExceptionGuardPlan.self
    )

    static func exceptionGuardPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let plan = exceptionGuardPlanEntry else { return nil }
        var output = [UInt64](repeating: 0, count: outputCapacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress, inputBuffer.count, outputBuffer.baseAddress, outputCapacity)
            }
        }
        guard written != UInt64.max, written <= UInt64(outputCapacity) else { return nil }
        return Array(output.prefix(Int(written)))
    }
}
