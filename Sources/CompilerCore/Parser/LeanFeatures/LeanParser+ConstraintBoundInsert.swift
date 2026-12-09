import Foundation

extension LeanParser {
    private typealias ConstraintBoundInsertEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let constraintBoundInsertEntry = featureSymbol(
        "kswiftk_lean_parser_constraint_bound_insert", as: ConstraintBoundInsertEntry.self
    )

    static func constraintBoundInsert(input: [UInt64], capacity: Int) -> [UInt64]? {
        guard let entry = constraintBoundInsertEntry else { return nil }
        let input = input
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, capacity)
            }
        }
        guard written != UInt64.max, written <= UInt64(capacity) else { return nil }
        return Array(output.prefix(Int(written)))
    }
}
