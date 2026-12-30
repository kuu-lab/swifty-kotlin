import Foundation
import CompilerBackend
@testable import CompilerTestSupport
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

@Suite
struct HiddenDslNominalPropertyReadTests {
    private let declarations = """
        @DslMarker annotation class Marker
        @DslMarker annotation class Different
        @Marker class Outer(val secret:String)
        @Marker class Inner
        @Marker class Near(val secret:Int)
        @Marker class ExtInner
        @Different class Other
        class Far(val secret:Boolean)
        val ExtInner.secret:String get()="near"
        val secret:String="global"
        """
    private let shared = """
        fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
        """
    private let invalid = """
        fun Outer.hidden(x:Inner):String=use(x){secret}
        fun Outer.hiddenLiteral():Inner.()->String={secret}
        fun Far.hiddenFar(x:Outer,y:Inner):String=use(x){use(y){secret}}
        """
    private let valid = """
        fun Outer.nearer(x:Near):Int=use(x){secret}
        fun Outer.explicit(x:Inner):String=use(x){this@explicit.secret}
        fun Outer.unrelated(x:Other):String=use(x){secret}
        fun Outer.local(x:Inner):Boolean=use(x){val secret=true; secret}
        fun Outer.nearerExtension(x:ExtInner):String=use(x){secret}
        """

    @Test(arguments: [false, true], [false, true])
    func actualHiddenReceiverDoesNotFallThrough(imported: Bool, shouldReject: Bool) throws {
        let consumer = shared + "\n" + (shouldReject ? invalid : valid)
        func check(_ context: CompilationContext, prefix: [String]) throws {
            let sema = try #require(context.sema)
            let diagnostics = context.diagnostics.diagnostics.filter { $0.severity == .error }
            let outer = try #require(sema.symbols.lookup(fqName: (prefix + ["Outer", "secret"]).map(context.interner.intern)))
            let outerReads = sema.bindings.identifierSymbols.values.filter { $0 == outer }
            if shouldReject {
                #expect(diagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-DSLMARKER", count: 3),
                    "\(diagnostics)")
                #expect(outerReads.isEmpty)
                let farther = try #require(sema.symbols.lookup(fqName: (prefix + ["Far", "secret"]).map(context.interner.intern)))
                #expect(!sema.bindings.identifierSymbols.values.contains(farther))
                let global = try #require(sema.symbols.lookupAll(fqName: (prefix + ["secret"]).map(context.interner.intern)).first {
                    sema.symbols.extensionPropertyReceiverType(for: $0) == nil
                        && sema.symbols.symbol($0)?.kind == .property
                })
                #expect(!sema.bindings.identifierSymbols.values.contains(global))
            } else {
                try #require(diagnostics.isEmpty, "\(diagnostics)")
                #expect(outerReads.count == 2)
                let nearer = try #require(sema.symbols.lookup(fqName: (prefix + ["Near", "secret"]).map(context.interner.intern)))
                #expect(sema.bindings.identifierSymbols.values.filter { $0 == nearer }.count == 1)
                let extensionProperty = try #require(sema.symbols.lookupAll(fqName: (prefix + ["secret"]).map(context.interner.intern)).first {
                    sema.symbols.extensionPropertyReceiverType(for: $0) != nil
                })
                #expect(sema.bindings.identifierSymbols.values.filter { $0 == extensionProperty }.count == 1)
            }
        }
        if !imported {
            let context = CompilerTestSupport.makeContextFromSource(declarations + "\n" + consumer, includeStdlib: false)
            try runSema(context)
            try check(context, prefix: [])
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("DslProperty.kklib")
        try withTemporaryFile(contents: "package adapters\n" + declarations) { input in
            let options = CompilerOptions(moduleName: "DslProperty", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: "package client\nimport adapters.*\n" + consumer) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context, prefix: ["adapters"])
        }
    }

    @Test
    func unrelatedShortNameAnnotationDoesNotHideNominalProperty() throws {
        let context = try semaContext(from: """
            annotation class DslMarker
            @DslMarker annotation class Marker
            @Marker class Outer(val secret:Int)
            @Marker class Inner
            fun Outer.probe():Inner.()->Int={secret}
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let property = try #require(sema.symbols.lookup(fqName: ["Outer", "secret"].map(context.interner.intern)))
        #expect(sema.bindings.identifierSymbols.values.filter { $0 == property }.count == 1)
    }

    @Test
    func nullableHiddenReceiverStillReportsUnsafePropertyRead() throws {
        _ = try semaContext(from: """
            @DslMarker annotation class Marker
            @Marker class Outer(val secret:Int)
            @Marker class Inner
            fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
            fun Outer?.probe(x:Inner):Int=use(x){secret}
            """, expecting: [.error("KSWIFTK-SEMA-0026")], includeStdlib: false)
    }

}
