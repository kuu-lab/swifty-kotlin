struct TestSuiteHook {
    let name: String
    let isDeclaredInSuite: Bool
    let isPrivate: Bool
    let beforeClass: Bool
    let afterClass: Bool
}

extension LeanParser {
    private typealias CompareHookNames = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt8
    private typealias TestSuiteHookPlan = @convention(c) (
        UnsafePointer<UInt8>, Int, UInt8, UnsafeRawPointer, CompareHookNames,
        UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let testSuiteHookEntry = featureSymbol(
        "kswiftk_lean_parser_test_suite_hooks", as: TestSuiteHookPlan.self
    )

    static func testSuiteHooks(_ hooks: [TestSuiteHook], hasSuite: Bool) -> (before: [Int], after: [Int])? {
        guard !hooks.isEmpty else { return ([], []) }
        guard let entry = testSuiteHookEntry else { return nil }
        let flags: [UInt8] = hooks.map { hook in
            (hook.isDeclaredInSuite ? 1 : 0) | (hook.isPrivate ? 2 : 0)
                | (hook.beforeClass ? 4 : 0) | (hook.afterClass ? 8 : 0)
        }
        let count = hooks.count
        var output = Array(repeating: UInt64.max, count: 1 + 2 * count)
        let nameLT: CompareHookNames = { context, lhs, rhs in
            let hooks = context.assumingMemoryBound(to: TestSuiteHook.self)
            return hooks[lhs].name < hooks[rhs].name ? 1 : 0
        }
        let written = hooks.withUnsafeBufferPointer { candidates in
            flags.withUnsafeBufferPointer { input in
                output.withUnsafeMutableBufferPointer { result in
                    entry(input.baseAddress!, count, hasSuite ? 1 : 0, candidates.baseAddress!, nameLT,
                          result.baseAddress!, result.count)
                }
            }
        }
        guard written >= 1, written <= UInt64(output.count),
              output[0] <= UInt64(count), output[0] < written,
              written - 1 - output[0] <= UInt64(count) else { return nil }
        let beforeEnd = 1 + Int(output[0])
        let indices = output[1..<Int(written)]
        guard indices.allSatisfy({ $0 < UInt64(count) }) else { return nil }
        return (indices[..<beforeEnd].map(Int.init), indices[beforeEnd...].map(Int.init))
    }
}
