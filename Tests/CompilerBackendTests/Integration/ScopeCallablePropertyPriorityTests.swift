import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct ScopeCallablePropertyPriorityTests {
    private let expected = "16\ngetters:1\n11\n4\n16\n5\n99\n6\n7\n8\n18\n10\nnull\ngetters:1\n13\ngetters:2\n17\n6\n"
    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }
    private func fixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/scope_callable_property_priority.kt"), encoding: .utf8)
    }




    @Test
    func importedLibraryPriorityMatchesJVM() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let source = try fixture()
        let main = try #require(source.range(of: "fun main() {"))
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        try ("package callbacks\n" + source[..<main.lowerBound]).write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ScopeAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import callbacks.*\n" + source[main.lowerBound...]).write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ScopeConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expected)
    }

    @Test(arguments: ["explicit", "alias", "wildcard", "explicitFunction", "aliasFunction", "sameTierFunction", "missing"])
    func importTiersStayDistinct(_ mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        try """
        package callbacks
        class Holder(val seed: Int)
        val Holder.apply: ((Int) -> Int) -> Int get() = { transform -> transform(seed) }
        """.write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ImportsAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        let imports: String = switch mode {
        case "explicit": "import callbacks.Holder\nimport callbacks.apply\n"
        case "alias": "import callbacks.Holder\nimport callbacks.apply as operation\n"
        case "wildcard": "import callbacks.*\n"
        case "explicitFunction": "import callbacks.*\nimport kotlin.apply\n"
        case "aliasFunction": "import callbacks.*\nimport kotlin.also as apply\n"
        case "sameTierFunction": "import callbacks.Holder\nimport callbacks.apply\nimport kotlin.apply\n"
        default: "import callbacks.Holder\n"
        }
        let call: String
        let expectedOutput: String
        if mode == "aliasFunction" {
            call = "println(Holder(8).apply { println(it.seed) }.seed)"
            expectedOutput = "8\n8\n"
        } else {
            let name = mode == "alias" ? "operation" : "apply"
            call = "println(Holder(8).\(name) { it * 2 })"
            expectedOutput = "16\n"
        }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try (imports + "fun main() { \(call) }").write(toFile: input, atomically: true, encoding: .utf8)
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ImportsConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        ))
        if ["explicitFunction", "sameTierFunction", "missing"].contains(mode) {
            #expect(result.exitCode != 0)
            #expect(result.diagnostics.contains { $0.severity == .error && $0.message.contains("it") })
        } else {
            try assertCompilationSucceeded(result)
            let execution = try CommandRunner.run(executable: output, arguments: [])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == expectedOutput)
        }
    }

    @Test(arguments: ["explicit", "alias", "explicitFoo", "aliasFoo"])
    func explicitGetterPrecedesSamePackageGetter(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let model = directory.appendingPathComponent("model.kt").path
        let other = directory.appendingPathComponent("other.kt").path
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let library = directory.appendingPathComponent("Api").path
        let callee = mode.hasSuffix("Foo") ? "foo" : "apply"
        let importedName = mode.hasPrefix("alias") ? "operation" : callee
        let alias = mode.hasPrefix("alias") ? " as \(callee)" : ""
        try "package model\nclass Holder(val seed: Int)".write(toFile: model, atomically: true, encoding: .utf8)
        try """
        package other
        import model.Holder
        val Holder.\(importedName): (Holder.() -> Unit) -> Int get() = { 1 }
        """.write(toFile: other, atomically: true, encoding: .utf8)
        try """
        package current
        import model.Holder
        import other.\(importedName)\(alias)
        val Holder.\(callee): (Holder.() -> Unit) -> Int get() = { 2 }
        fun main() { println(Holder(8).\(callee) { }) }
        """.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PriorityAPI", inputs: [model, other], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PriorityConsumer", inputs: [input],
            outputPath: output, emit: .executable, searchPaths: [library + ".kklib"],
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "1\n")
    }


}

@testable import CompilerBackend
@testable import CompilerTestSupport

@Suite
struct ExplicitExtensionReadOnlyImportTierTests {
    @Test(arguments: [false, true], ["readOnly", "absent", "inapplicable", "writable", "sameTier"])
    func selectedImportPropertyOwnsAssignment(imported: Bool, variant: String) throws {
        let model = """
            package model
            interface Parent
            interface Child : Parent
            class Both : Child
            """
        let low = """
            package low
            import model.Child
            var Child.slot: String get() = "low"; set(value) {}
            """
        let high: String
        switch variant {
        case "inapplicable":
            high = """
                package high
                class Other
                val Other.slot: String get() = "other"
                """
        case "writable":
            high = """
                package high
                import model.Parent
                var Parent.slot: String get() = "high"; set(value) {}
                """
        default:
            high = """
                package high
                import model.Parent
                val Parent.slot: String get() = "high"
                """
        }
        let imports = switch variant {
        case "absent": ""
        case "sameTier": "import high.*\n"
        default: "import high.slot\n"
        }
        let client = """
            package client
            import model.Both
            \(imports)import low.*
            fun direct(x: Both) { x.slot = "value" }
            fun safe(x: Both?) { x?.slot = "value" }
            """
        func check(_ ctx: CompilationContext) throws {
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let lowProperty = try #require(sema.symbols.lookup(fqName: ["low", "slot"].map(ctx.interner.intern)))
            let lowSetter = try #require(sema.symbols.extensionPropertySetterAccessor(for: lowProperty))
            if variant == "readOnly" {
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 2, "\(errors)")
                #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0014" })
                #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == lowSetter })
                return
            }
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let expected: SymbolID
            if variant == "writable" {
                expected = try #require(sema.symbols.lookup(fqName: ["high", "slot"].map(ctx.interner.intern)))
            } else {
                expected = lowProperty
            }
            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: expected))
            let calls = sema.bindings.callBindings.filter { $0.value.chosenCallee == setter }
            #expect(calls.count == 2)
            #expect(calls.values.allSatisfy { $0.parameterMapping == [0: 0] })
            #expect(calls.keys.allSatisfy { sema.bindings.identifierSymbol(for: $0) == expected })
        }

        if !imported {
            try withTemporaryFiles(contents: [model, high, low, client]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ReadOnlyTier.kklib")
        try withTemporaryFiles(contents: [model, high, low]) { inputs in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: "ReadOnlyTier", inputs: inputs, outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: client) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }
}
