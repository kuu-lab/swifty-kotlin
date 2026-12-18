import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testKotlinTestAssertionFamilies() throws {
        let cases = ["types", "failures", "contains", "content", "tolerance", "callable_helpers"]
        var sources: [String] = []
        var expected = ""
        for name in cases {
            let caseName = "kotlin_test_" + name
            var source = try diffCaseSource(caseName + ".kt", file: #filePath)
                .replacingOccurrences(of: "fun main()", with: "fun runCase()")
            let importIndex = try #require(source.range(of: "import kotlin.test.*")?.lowerBound)
            source.insert(contentsOf: "package family_" + name + "\n", at: importIndex)
            sources.append(source)
            expected += try diffCaseSource(caseName + ".expected", file: #filePath)
        }
        sources.append("fun main() {\n" + cases.map { "family_" + $0 + ".runCase()" }.joined(separator: "\n") + "\n}")
        try compileAndRunKotlinSources(
            sources, expectedOutput: expected, moduleName: "KotlinTestAssertionFamilies",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testKotlinTestAssertionFamiliesLazyMessages() throws {
        try compileAndRunKotlin(
            diffCaseSource("kotlin_test_families_lazy.kt", file: #filePath),
            expectedOutput: diffCaseSource("kotlin_test_families_lazy.expected", file: #filePath),
            moduleName: "KotlinTestAssertionFamiliesLazyMessages",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKotlinTestBasicAssertions() throws {
        let cases = ["true", "false", "equals", "not_equals", "identity", "null", "fail", "expect", "todo"]
        var sources: [String] = []
        var expected = ""
        for name in cases {
            let caseName = "kotlin_test_" + name
            var source = try diffCaseSource(caseName + ".kt", file: #filePath)
                .replacingOccurrences(of: "fun main()", with: "fun runCase()")
            let importIndex = try #require(source.range(of: "import kotlin.test.*")?.lowerBound)
            source.insert(contentsOf: "package fixture_" + name + "\n", at: importIndex)
            sources.append(source)
            expected += try diffCaseSource(caseName + ".expected", file: #filePath)
        }
        sources.append("fun main() {\n" + cases.map { "fixture_" + $0 + ".runCase()" }.joined(separator: "\n") + "\n}")
        try compileAndRunKotlinSources(
            sources,
            expectedOutput: expected,
            moduleName: "KotlinTestBasicAssertions",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testKotlinTestBasicAssertionsLazyMessages() throws {
        try compileAndRunKotlin(
            diffCaseSource("kotlin_test_lazy_messages.kt", file: #filePath),
            expectedOutput: diffCaseSource("kotlin_test_lazy_messages.expected", file: #filePath),
            moduleName: "KotlinTestBasicAssertionsLazyMessages",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func booleanBitwiseIntrinsicCallableReference(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("boolean_bitwise_member_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nand\nor\nxor\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\n",
            moduleName: "KUU4092BooleanBitwiseCallableReference",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optimizationLevel == 0 ? .O0 : .O2
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func booleanNotIntrinsicCallableReference(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("boolean_not_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nfalse\ntrue\nfalse\nfalse\n",
            moduleName: "KUU2341BooleanNotCallableReference",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optimizationLevel == 0 ? .O0 : .O2
        )
    }
}
