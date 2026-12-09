extension LeanParser {
    private static let runtimePackageRootPlanEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_package_root_plan",
        as: RuntimePackageRootPlan.self
    )

    private typealias RuntimePackageRootPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    static func runtimePackageRootPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let entry = runtimePackageRootPlanEntry, !input.isEmpty, outputCapacity > 0 else { return nil }
        var output = [UInt64](repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }
}
