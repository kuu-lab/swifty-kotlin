#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        ("k: Int, v", #""a" to 1"#, "component1()", "String", "Int"),
        ("k, v: String", #""a" to 1"#, "component2()", "Int", "String"),
        ("_: Int, _", #""a" to 1"#, "component1()", "String", "Int"),
        ("k: String, _", "null as String? to 1", "component1()", "String?", "String"),
    ])
    func typedForDestructuringRejectsIncompatibleEntries(
        entries: String, pair: String, component: String, actual: String, expected: String
    ) throws {
        let source = "fun main() { for ((\(entries)) in listOf(\(pair))) {} }"
        try withWorkspace { root in
            let (status, diagnostics) = try compile(source, root: root, mode: .jvmJar)
            #expect(status != 0)
            let errors = diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0468"])
            #expect(errors.first?.message.contains("'\(component)' returns '\(actual)', but '\(expected)' is expected") == true)
        }
    }

}
#endif
