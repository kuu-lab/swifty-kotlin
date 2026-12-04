extension LeanParser {
    private typealias ArrayClassLiteralPlan = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let arrayClassLiteralEntry = featureSymbol(
        "kswiftk_lean_array_class_literal", as: ArrayClassLiteralPlan.self
    )

    static func isArrayClassLiteral(_ words: [UInt64]) -> Bool {
        let plan = requireLeanResult(arrayClassLiteralEntry)
        var accepted = UInt64.max
        let written = words.withUnsafeBufferPointer { input in
            plan(input.baseAddress, input.count, &accepted, 1)
        }
        return requireLeanResult(written == 1 && accepted <= 1 ? accepted == 1 : nil)
    }
}
