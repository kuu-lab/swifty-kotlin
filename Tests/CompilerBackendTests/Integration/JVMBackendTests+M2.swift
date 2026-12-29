#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    func assertJVM(_ source: String, _ expected: String, mode: EmitMode = .jvmClass, classpath: [String] = [], includeJVMRuntime: Bool = false) throws {
        try assertJVMOutput(source, expected: expected, mode: mode, classpath: classpath, includeJVMRuntime: includeJVMRuntime)
    }

    @Test
    func largeBranchAndWideLocalsVerify() throws {
        let largeBody = String(repeating: "println(\"unreachable\")\n", count: 2100)
        try assertJVM("fun main() { if (false) {\n" + largeBody + "} else { println(\"wide branch\") } }", "wide branch\n")
    }

    @Test(arguments: [
        "fun main() { val x = 1; x = 2 }",
        "fun main() { var x = 1; x = true }",
        "fun main() { println(missing) }",
        "fun main() { if (true) { val x = 1 }; println(x) }",
        "fun f(): Int { if (true) return 1 }; fun main() {}",
        "fun f(x: Int): Int = x; fun main() { f(true) }",
        "fun main() { while (1) {} }",
        "fun main() { break }",
        "fun main() { continue }",
        "fun main() { var x: Int; println(x) }",
        "fun main() { val x: Int; x = 1; x = 2 }",
        "fun main() { for (i in 1..3 step true) println(i) }",
        "fun main() { println(1) garbage }",
        "fun main() { var x = 1; @Missing x += 2 }",
        "fun main() { var x = 1; @Missing x = 2 }",
        "fun main() { var x = 1; x = @Missing 2 }",
        "fun main() { val x: @Missing Int = 1 }",
        "fun f(): @Missing Int = 1; fun main() {}",
        "fun main() where T : Any { println(1) }",
        "fun main() { var x = 1; x += 0.5 }",
    ])
    func rejectsInvalidOrUnsupportedM2Programs(source: String) throws {
        try assertJVMDiagnostics(source, severity: .error, expectedExitCode: 1, forbidICE: true, outputShouldBeAbsent: true)
    }
}
#endif
