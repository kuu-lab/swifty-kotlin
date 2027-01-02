import Foundation
import CompilerBackend
@testable import CompilerTestSupport
@testable import CompilerCore
import JVMFrontend
import Testing

@Suite(.serialized)
struct GenericExtensionPropertyInvocationTests {
    private let expected = "typed\n8\n2\nnominal\n8\n42\necho\n9\ntyped\ntyped\nchanged\nchanged\nidentity\nprefix\nchanged\nnull\nreads:3\nchanged\nreads:4\nchanged\ndirect\nbound\ntrue\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\ntrue\nfalse\ncaptured\n"
    private func fixture() throws -> String {
        let repository = backendIntegrationRepositoryRoot(from: #filePath)
        return try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/generic_extension_property_invocation.kt"), encoding: .utf8)
    }


    @Test
    func importedLibraryRetainsPropertyAndInvokeTypes() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let source = try fixture()
        let main = try #require(source.range(of: "fun main() {"))
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        let level = try #require(OptimizationLevel(rawValue: 0))
        try ("package callbacks\n" + source[..<main.lowerBound] + "\nval <reified T> T.accessorKind: (Any) -> Boolean\n    inline get() = { it is T }\n").write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "GenericAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let consumer = String(source[main.lowerBound...]).replacingOccurrences(of: "fun main() {", with: "fun matrixMain() {")
        try ("import callbacks.*\n" + consumer + "\nfun main() { matrixMain(); println(1.accessorKind(1)); println(1.accessorKind(\"x\")) }\n").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "GenericConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let execution = try CommandRunner.run(executable: output, arguments: [])
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout == expected + "true\nfalse\n")
        let invalidConsumers = [
            "fun main() { println(Box<String?>(null).bounded) }",
            "fun main() { println(Box(\"text\").callback(1)) }",
            "fun main() { val box = Box(\"text\"); box.entry = 1 }",
            "fun main() { with(BoundedProvider<String>()) { println(Box(1).boundRead()) } }",
            "fun <U> erased(u: U): Boolean = u.kind(1)\nfun main() { println(erased(1)) }",
        ]
        for (index, invalid) in invalidConsumers.enumerated() {
            let badInput = directory.appendingPathComponent("invalid\(index).kt").path
            try ("import callbacks.*\n" + invalid).write(toFile: badInput, atomically: true, encoding: .utf8)
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "InvalidGenericConsumer", inputs: [badInput],
                outputPath: directory.appendingPathComponent("invalid\(index)").path, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            ))
            #expect(result.exitCode != 0, "Imported invalid consumer \(index) must be rejected")
            #expect(result.diagnostics.contains { $0.severity == .error })
        }
    }

}

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ExpectActualExtensionPropertyMemberCallExecutionTests {
    @Test
    func pairedExtensionPropertyMemberCallsUseTheActualGetter() throws {
        let optimization = try #require(OptimizationLevel(rawValue: 0))
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        try withTemporaryFiles(contents: [
            """
            package x
            expect abstract class B
            expect val B.n: String
            """,
            """
            package x
            actual abstract class B {
                actual override fun hashCode(): Int = n.hashCode()
                actual override fun equals(other: Any?): Boolean = n.length == 4
                actual override fun toString(): String = "base"
            }
            private val Impl: B = object : B() {}
            actual val B.n: String get() = toString()
            fun main() {
                Impl.hashCode()
                Impl.equals(Impl)
            }
            """,
        ]) { inputs in
            let output = directory.appendingPathComponent("expect-actual-extension-property-member-call").path
            let options = CompilerOptions(
                moduleName: "ExpectActualExtensionPropertyMemberCall",
                inputs: inputs,
                outputPath: output,
                emit: .object,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: optimization,
                includeStdlib: false,
                stdlibLibraryPath: nil,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(
                makeTestDriver().runForTesting(options: options),
                context: "paired extension property used as a member-call receiver in actual members"
            )

            let objectPath = output + ".o"
            let symbols = try CommandRunner.run(
                executable: CommandRunner.resolveExecutable("nm", fallback: "/usr/bin/nm"),
                arguments: ["-u", objectPath]
            )
            #expect(symbols.exitCode == 0, "nm failed: \(symbols.stderr)")

            let symbolLines = symbols.stdout.split(separator: "\n")
            let referencesBareGetter = symbolLines.contains { line in
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard let symbol = fields.last else { return false }
                return symbol.drop(while: { $0 == "_" }) == "get"
            }
            #expect(!referencesBareGetter, "object references an unresolved bare _get symbol")
        }
    }
}
#endif

@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct ExtensionCallablePropertyTests {
    private let expected = "7\n8\ngetters:2\n9\nreceiver;getter;arg;\n11\n16\n16\ntyped\n42\n20\n99\n7\n22\n22\nnull\nabsent:\n10\n8\n"
    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }
    private func fixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/extension_property_callback_invocation.kt"), encoding: .utf8)
    }


    @Test
    func importedGettersAndGenericFunctionTypesSurviveLibraryRoundTrip() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        func compile(_ source: String, module: String, emit: EmitMode, libraries: [String] = []) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt").path
            let output = directory.appendingPathComponent(module).path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(moduleName: module, inputs: [input], outputPath: output,
                                          emit: emit, searchPaths: libraries, target: defaultTargetTriple(),
                                          optLevel: level, stdlibLibraryPath: stdlib)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }
        let source = try fixture()
        let main = try #require(source.range(of: "fun main() {"))
        let producer = "package callbacks\n" + source[..<main.lowerBound]
        let library = try compile(producer, module: "Callbacks", emit: .library)
        let consumer = "import callbacks.*\n" + source[main.lowerBound...]
        let output = try compile(consumer, module: "Consumer", emit: .executable, libraries: [library])
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expected)
    }

    @Test
    func lexicalPriorityAndConcreteGenericOwner() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Api").path
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try """
        package callbacks
        open class Box<T>(val value: T) {
            val String.read: () -> T get() = { value }
        }
        val Int.callback: () -> Int get() = { 10 }
        """.write(toFile: api, atomically: true, encoding: .utf8)
        try """
        import callbacks.*
        class TextBox: Box<String>("typed") {
            fun use(): String = "".read()
        }
        fun main() {
            val callback: Int.() -> Int = { 20 }
            println(1.callback())
            println(TextBox().use())
        }
        """.write(toFile: input, atomically: true, encoding: .utf8)
        let producer = CompilerOptions(moduleName: "Api", inputs: [api], outputPath: library,
                                       emit: .library, target: defaultTargetTriple(), optLevel: level,
                                       stdlibLibraryPath: stdlib)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: producer))
        let consumer = CompilerOptions(moduleName: "Consumer", inputs: [input],
                                       outputPath: output, emit: .executable,
                                       searchPaths: [library + ".kklib"],
                                       target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib)
        let result = try compileAndRunBackendExecutable(options: consumer, executable: output)
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "20\ntyped\n")
    }

    @Test(arguments: ["explicit", "alias", "missing"])
    func libraryImportsControlGetterVisibility(_ mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let libraryOutput = directory.appendingPathComponent("Api").path
        try "package callbacks\nclass Holder\nval Holder.callback: (Int) -> Int get() = { it }\n"
            .write(toFile: api, atomically: true, encoding: .utf8)
        let producer = CompilerOptions(moduleName: "Api", inputs: [api], outputPath: libraryOutput,
                                       emit: .library, target: defaultTargetTriple(), stdlibLibraryPath: stdlib)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: producer))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let imports = switch mode {
        case "explicit": "import callbacks.callback\n"
        case "alias": "import callbacks.callback as renamed\n"
        default: ""
        }
        let name = mode == "alias" ? "renamed" : "callback"
        let source = "import callbacks.Holder\n" + imports + "fun main() { println(Holder().\(name)(7)) }\n"
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let consumer = CompilerOptions(moduleName: "Consumer", inputs: [input], outputPath: output,
                                       emit: .executable, searchPaths: [libraryOutput + ".kklib"],
                                       target: defaultTargetTriple(), stdlibLibraryPath: stdlib)
        if mode == "missing" {
            let context = CompilerDriver().runFrontend(options: consumer).context
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
        } else {
            let result = try compileAndRunBackendExecutable(options: consumer, executable: output)
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "7\n")
        }
    }

    @Test(arguments: ["nullable", "wrongArgument", "namedArgument", "typeArguments", "missingReceiver", "nonCallable", "private", "missingImport", "super", "lexicalRead"])
    func invalidInvocationsStayRejected(_ kind: String) throws {
        let api = "/tmp/callback-api-\(UUID().uuidString).kt"
        let caller = "/tmp/callback-caller-\(UUID().uuidString).kt"
        var declaration = "class Holder\nval Holder.callback: (Int) -> Int get() = { it }\n"
        let call: String
        switch kind {
        case "nullable":
            declaration = "class Holder\nval Holder.callback: (() -> Int)? get() = null\n"
            call = "Holder().callback()"
        case "wrongArgument": call = "Holder().callback(\"bad\")"
        case "namedArgument": call = "Holder().callback(value = 7)"
        case "typeArguments": call = "Holder().callback<Int>(7)"
        case "missingReceiver":
            declaration = "class Holder\nval Holder.callback: String.() -> Int get() = { length }\n"
            call = "Holder().callback()"
        case "nonCallable":
            declaration = "class Holder\nval Holder.callback: Int get() = 7\n"
            call = "Holder().callback()"
        case "missingImport": call = "Holder().callback(7)"
        case "lexicalRead":
            declaration = "class Holder\n"
            call = "1.callback"
        case "super":
            declaration = "open class Holder\nval Holder.callback: () -> Int get() = { 7 }\n"
            call = "Child().run()"
        default:
            declaration = "class Holder\nprivate val Holder.callback: () -> Int get() = { 7 }\n"
            call = "Holder().callback()"
        }
        let options = CompilerOptions(moduleName: "InvalidCallback", inputs: [api, caller], outputPath: "/tmp/invalid-callback",
                                      emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath())
        let imports = kind == "missingImport" ? "import callbacks.Holder\n" : "import callbacks.*\n"
        let extra = kind == "super" ? "class Child: Holder() { fun run(): Int = super.callback() }\n" : ""
        let setup = kind == "lexicalRead" ? "val callback: Int.() -> Int = { 20 }; " : ""
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: [
            api: Data(("package callbacks\n" + declaration).utf8),
            caller: Data((imports + extra + "fun main() { \(setup)println(\(call)) }\n").utf8)
        ]).context
        #expect(context.diagnostics.hasError, "\(kind): \(context.diagnostics.diagnostics)")
        if kind == "private" {
            #expect(context.diagnostics.diagnostics.contains { $0.message.contains("private") })
        }
    }
}

@Suite
struct ImplicitExtensionPropertyReceiverTierTests {
    private let declarations = """
        class Carrier
        val Carrier.label:String get()="ordinary"
        class NullableCarrier(val label:Int)
        val NullableCarrier?.label:String get()="nullable extension"
        class SameOwner(val label:Int)
        val SameOwner.label:String get()="extension"
        class Other
        class Box<T>(val item:T)
        val <T:Any> Box<T>.boundedLabel:T get()=item
        """

    private let controls = """
        fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
        class Outer(val label:Int, val boundedLabel:Int) {
            fun nearerExtension(x:Carrier):String=use(x){label}
            fun nullableExtension(x:NullableCarrier?):String=use(x){label}
            fun outerNominal(x:Other):Int=use(x){label}
            fun sameReceiverNominal(x:SameOwner):Int=use(x){label}
            fun localShadow(x:Carrier):Boolean=use(x){val label=true; label}
            fun nullableInapplicable(x:Carrier?):Int=use(x){label}
            fun genericExtension(x:Box<String>):String=use(x){boundedLabel}
            fun failedBound(x:Box<String?>):Int=use(x){boundedLabel}
        }
        fun direct(x:Carrier):String=x.label
        fun safe(x:Carrier?):String?=x?.label
        fun Carrier.implicit():String=label
        """
    @Test(arguments: [false, true])
    func nearerOrdinaryExtensionUsesItsReceiverBeforeOuterNominal(imported: Bool) throws {
        func check(_ context: CompilationContext, prefix: [String]) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let interner = context.interner
            let reads = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .nameRef(name, _) = expr,
                      ["label", "boundedLabel"].contains(interner.resolve(name))
                else { return nil }
                return ExprID(rawValue: Int32(index))
            }
            // The two overloads share the name but have distinct declared receivers.
            let labels = sema.symbols.lookupAll(fqName: (prefix + ["label"]).map(interner.intern))
            let carrier = try #require(sema.symbols.lookup(fqName: (prefix + ["Carrier"]).map(interner.intern)))
            let nullableCarrier = try #require(sema.symbols.lookup(fqName: (prefix + ["NullableCarrier"]).map(interner.intern)))
            for (owner, count) in [(carrier, 2), (nullableCarrier, 1)] {
                let property = try #require(labels.first { candidate in
                    guard let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate),
                          case let .classType(cls) = sema.types.kind(of: sema.types.makeNonNullable(receiver))
                    else { return false }
                    return cls.classSymbol == owner
                })
                let selected = reads.filter { sema.bindings.identifierSymbol(for: $0) == property }
                #expect(selected.count == count)
                #expect(selected.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
            }
            let generic = try #require(sema.symbols.lookup(fqName: (prefix + ["boundedLabel"]).map(interner.intern)))
            let genericReads = reads.filter { sema.bindings.identifierSymbol(for: $0) == generic }
            #expect(genericReads.count == 1)
            #expect(genericReads.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
            let outer = prefix.isEmpty ? ["Outer"] : ["client", "Outer"]
            for (owner, name, count) in [
                (outer, "label", 2),
                (outer, "boundedLabel", 1),
                (prefix + ["SameOwner"], "label", 1),
            ] {
                let property = try #require(sema.symbols.lookup(fqName: (owner + [name]).map(interner.intern)))
                let selected = reads.filter { sema.bindings.identifierSymbol(for: $0) == property }
                #expect(selected.count == count)
                #expect(selected.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.intType })
            }
        }
        if !imported {
            try check(semaContext(from: declarations + "\n" + controls, includeStdlib: false), prefix: [])
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("PropertyTier.kklib")
        try withTemporaryFile(contents: "package adapters\n" + declarations) { input in
            let options = CompilerOptions(moduleName: "PropertyTier", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: "package client\nimport adapters.*\n" + controls) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context, prefix: ["adapters"])
        }
    }
    @Test(arguments: ["explicit", "alias", "missing", "private"])
    func nearerExtensionRequiresOrdinaryVisibility(mode: String) throws {
        let propertyName = mode == "alias" ? "chosen" : "label"
        let imports = switch mode {
        case "explicit": "import adapters.label"
        case "private": "import adapters.*"
        case "alias": "import adapters.label as chosen"
        default: ""
        }
        let isVisible = mode == "explicit" || mode == "alias"
        let receiverProperty = mode == "private" ? "private val" : "val"
        let context = CompilerTestSupport.makeContextFromSources([
            "package adapters\nclass Carrier\n\(receiverProperty) Carrier.label:String get()=\"ordinary\"",
            """
            package client
            import adapters.Carrier
            \(imports)
            fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
            class Outer(val \(propertyName):Int) {
                fun test(x:Carrier):\(isVisible ? "String" : "Int")=use(x){\(propertyName)}
            }
            """,
        ], includeStdlib: false)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let interner = context.interner
        let expected = isVisible ? ["adapters", "label"] : ["client", "Outer", propertyName]
        let property = try #require(sema.symbols.lookup(fqName: expected.map(interner.intern)))
        let selected = sema.bindings.identifierSymbols.filter { $0.value == property }
        #expect(selected.count == 1)
        #expect(selected.keys.allSatisfy {
            sema.bindings.exprType(for: $0) == (isVisible ? sema.types.stringType : sema.types.intType)
        })
    }
    @Test
    func nearerExtensionDoesNotRequireHiddenDslOuterReceiver() throws {
        let context = try semaContext(from: """
            @DslMarker annotation class Scope
            @Scope class Outer(val label:Int)
            @Scope class Inner
            val Inner.label:String get()="inner"
            fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
            fun Outer.test(x:Inner):String=use(x){label}
            """, bundledStdlibFiles: ["kotlin/DslMarker.kt"])
        let sema = try #require(context.sema)
        let property = try #require(sema.symbols.lookup(fqName: [context.interner.intern("label")]))
        let bindings = sema.bindings.identifierSymbols.filter { $0.value == property }
        #expect(bindings.count == 1)
        #expect(bindings.keys.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
    }

    @Test(arguments: [false, true])
    func ordinaryGetterSpecificityWinsWithinNearerTier(reverse: Bool) throws {
        let declarations = [
            "val Parent.label:Int get()=1",
            "val Child.label:String get()=\"child\"",
        ]
        let context = try semaContext(from: """
            interface Parent
            interface Child:Parent
            class Both:Child
            \((reverse ? Array(declarations.reversed()) : declarations).joined(separator: "\n"))
            class Outer(val label:Boolean) {
                fun pick(x:Both):String=use<Both,String>(x){label}
            }
            fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let child = try #require(sema.symbols.lookup(fqName: [interner.intern("Child")]))
        let selected = try #require(sema.symbols.lookupAll(fqName: [interner.intern("label")]).first { property in
            guard let receiver = sema.symbols.extensionPropertyReceiverType(for: property),
                  case let .classType(cls) = sema.types.kind(of: receiver)
            else { return false }
            return cls.classSymbol == child
        })
        let reads = sema.bindings.identifierSymbols.filter { $0.value == selected }
        #expect(reads.count == 1)
        #expect(reads.keys.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
    }
    @Test(arguments: [false, true])
    func equallyApplicableNearerGettersRemainAmbiguous(reverse: Bool) throws {
        let declarations = [
            "val Left.label:String get()=\"left\"",
            "val Right.label:String get()=\"right\"",
        ]
        let context = try semaContext(from: """
            interface Left
            interface Right
            class Both:Left,Right
            \((reverse ? Array(declarations.reversed()) : declarations).joined(separator: "\n"))
            class Outer(val label:String) {
                fun pick(x:Both):String=use<Both,String>(x){label}
            }
            fun <T,R> use(receiver:T, block:T.()->R):R=receiver.block()
            """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
        let sema = try #require(context.sema)
        let outer = try #require(sema.symbols.lookup(fqName: ["Outer", "label"].map(context.interner.intern)))
        #expect(!sema.bindings.identifierSymbols.values.contains(outer))
    }
}

#if canImport(Testing)
import CompilerBackend
@Suite
struct ImplicitExtensionSetterReceiverTests {
    private static let declarations = """
        package adapters
        class Inner(var storage: Int)
        var Inner.alias: Int
            get() = storage
            set(value) { storage = value }
        class Other
        """
    private static let calls = """
        fun <T,R> use(receiver: T, block: T.() -> R): R = receiver.block()
        fun setActive(x: Inner): Int { use(x) { alias = 17 }; return x.storage }
        fun Inner.setSelf(): Int { alias = 23; return storage }
        fun Inner.setOuter(x: Other): Int { use(x) { alias = 31 }; return storage }
        fun explicit(x: Inner): Int { x.alias = 41; return x.storage }
        fun local(): Int { var alias = 0; alias = 51; return alias }
        var global = 0
        fun setGlobal(): Int { global = 61; return global }
        fun Inner.setNominal(): Int { storage = 71; return storage }
        """

    @Test(arguments: [
        "fun Inner.bad() { alias = \"bad\" }",
        "val Inner.readOnly: Int get() = storage; fun Inner.bad() { readOnly = 1 }",
        "fun Inner.bad() { val alias = 0; alias = 2 }",
    ])
    func invalidAssignmentsRemainRejected(code: String) throws {
        try withTemporaryFile(contents: Self.declarations + "\n" + code) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], includeStdlib: false)
            try runSema(context)
            #expect(context.diagnostics.hasError)
        }
    }

    @Test(arguments: [false, true])
    func ordinarySetterRetainsReceiverAndValue(imported: Bool) throws {
        func check(_ context: CompilationContext) throws {
            try runToKIR(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let ast = try #require(context.ast)
            let property = try #require(sema.symbols.lookup(fqName: ["adapters", "alias"].map(context.interner.intern)))
            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
            let receiverType = try #require(sema.symbols.extensionPropertyReceiverType(for: property))
            let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == setter }
            #expect(bindings.count == 4)
            var implicitValues: Set<Int64> = []
            for (id, binding) in bindings {
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.identifierSymbol(for: id) == property)
                guard case let .localAssign(_, value, _) = ast.arena.expr(id),
                      case let .intLiteral(literal, _) = ast.arena.expr(value)
                else { continue }
                implicitValues.insert(literal)
                #expect(sema.bindings.implicitReceiverMemberReceiverType(for: id) == receiverType)
                if literal == 31 {
                    #expect(sema.bindings.implicitReceiverOuterReceiver(for: id) != nil)
                }
            }
            #expect(implicitValues == [17, 23, 31])
            let kir = try #require(context.kir)
            var emittedValues: Set<Int64> = []
            for function in findAllKIRFunctions(in: kir) {
                for instruction in function.body {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                          symbol == setter else { continue }
                    try #require(args.count == 2)
                    #expect(kir.arena.exprType(args[0]) == receiverType)
                    #expect(args[0] != args[1])
                    guard case let .intLiteral(value) = kir.arena.expr(args[1]) else {
                        Issue.record("Setter value must be the actual RHS literal")
                        continue
                    }
                    emittedValues.insert(value)
                }
            }
            #expect(emittedValues == [17, 23, 31, 41])
        }
        let consumer = "package client\nimport adapters.*\n" + Self.calls
        if !imported {
            try withTemporaryFiles(contents: [Self.declarations, consumer]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ImplicitSetter.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: "ImplicitSetter", inputs: [input], outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: consumer) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }
}
#endif
