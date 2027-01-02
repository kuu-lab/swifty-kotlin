import Foundation
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct NominalCallablePropertyTests {
    @Test(arguments: [false, true], [
        "bound", "unbound", "nearMatching", "uncontextual", "inferredGeneric", "propertyBound",
        "propertyUnbound", "genericBound", "genericUnbound", "ambiguous", "specific", "noViable",
        "hidden", "privateNear",
    ])
    func contextualExtensionPropertyReferenceSelectsApplicableLexicalTier(imported: Bool, mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ContextualProperty.kklib")
        func addDeclarations(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_lib/Lib.kt", contents: Data("""
                package lib
                open class V(val n: Int)
                class B<T>(n: Int) : V(n)
                class P<T : V>(val x: T)
                val V.item: Int get() = n
                val <T : V> T.generic: P<T> get() = P(this)
                val V.specific: Int get() = n
                private val V.hidden: Int get() = n
                """.utf8), origin: .bundledStdlib)
            _ = ctx.sourceManager.addFile(path: "__bundled_alt/Alt.kt", contents: Data("""
                package alt
                import lib.*
                val V.item: Int get() = n + 100
                val B<Int>.specific: Int get() = n + 100
                """.utf8), origin: .bundledStdlib)
        }
        if imported {
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "ContextualProperty", emit: .library,
                outputPath: artifact.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addDeclarations(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError)
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/contextual-property-reference.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addDeclarations(ctx) }
        let near = "val V.item: String get() = \"near\"\n"
        let genericNear = "val B<Int>.generic: String get() = \"near-generic\"\n"
        let declaration = switch mode {
        case "bound": near + "fun ref(v: V): () -> Int = v::item"
        case "unbound": near + "fun ref(): (V) -> Int = V::item"
        case "nearMatching": near + "fun ref(v: V): () -> String = v::item"
        case "uncontextual": near + "fun ref(v: V) = v::item"
        case "inferredGeneric": near + "fun <R> supply(ref: () -> R): R = ref()\nfun ref(v: V): String = supply(v::item)"
        case "propertyBound": "import kotlin.reflect.KProperty0\n" + near + "fun ref(v: V): KProperty0<Int> = v::item"
        case "propertyUnbound": "import kotlin.reflect.KProperty1\n" + near + "fun ref(): KProperty1<V, Int> = V::item"
        case "genericBound": genericNear + "fun ref(v: B<Int>): () -> P<B<Int>> = v::generic"
        case "genericUnbound": genericNear + "fun ref(): (B<Int>) -> P<B<Int>> = B<Int>::generic"
        case "ambiguous": "import alt.*\n" + near + "fun ref(v: V): () -> Int = v::item"
        case "specific": "import alt.*\nval B<Int>.specific: String get() = \"near\"\nfun ref(v: B<Int>): () -> Int = v::specific"
        case "noViable": near + "fun ref(v: V): () -> Boolean = v::item"
        case "hidden": "fun ref(v: V): () -> Int = v::hidden"
        default: "private " + near + "fun ref(v: V): () -> Int = v::item"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(("package app\nimport lib.*\n" + declaration).utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let reference = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        if ["ambiguous", "noViable", "hidden"].contains(mode) {
            let expectedCode = mode == "ambiguous" ? "KSWIFTK-SEMA-0003" : mode == "hidden" ? "KSWIFTK-SEMA-0022" : "KSWIFTK-SEMA-0469"
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == expectedCode }, "\(ctx.diagnostics.diagnostics)")
            if mode == "noViable" {
                #expect(sema.bindings.identifierSymbol(for: reference) == ctx.symbol("app.item"))
            }
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let expectedProperty = switch mode {
        case "nearMatching", "uncontextual", "inferredGeneric": "app.item"
        case "genericBound", "genericUnbound": "lib.generic"
        case "specific": "alt.specific"
        default: "lib.item"
        }
        let property = try #require(ctx.symbol(expectedProperty))
        #expect(sema.bindings.identifierSymbol(for: reference) == property)
        #expect(sema.bindings.isUnboundCallableRef(reference) == ["unbound", "propertyUnbound", "genericUnbound"].contains(mode))
        if mode == "genericBound" || mode == "genericUnbound" {
            guard case let .callableRef(receiver?, _, _) = ast.arena.expr(reference) else {
                Issue.record("Expected explicit receiver")
                return
            }
            let receiverType = try #require(sema.bindings.exprType(for: receiver))
            let substitution = try #require(sema.bindings.callableReferenceBinding(for: reference))
            #expect(substitution.chosenCallee == sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(substitution.substitutedTypeArguments == [receiverType])
            guard case let .functionType(functionType) = sema.types.kind(of: try #require(sema.bindings.exprType(for: reference))),
                  case let .classType(resultType) = sema.types.kind(of: functionType.returnType) else {
                Issue.record("Expected instantiated reference result")
                return
            }
            #expect(resultType.classSymbol == ctx.symbol("lib.P"))
            #expect(resultType.args == [.invariant(receiverType)])
        }
    }

    @Test(arguments: [false, true], [
        "bound", "unbound", "matchingNear", "genericExplicit", "wrong", "arity",
        "function", "wrongFunction", "nominalProperty", "nominalWrong", "topLevel",
    ])
    func explicitSamConstructorSelectsCompatibleCallableReference(imported: Bool, mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("SamProperty.kklib")
        func addDeclarations(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_lib/Lib.kt", contents: Data("""
                package lib
                class V(val n: Int)
                val V.item: Int get() = n
                """.utf8), origin: .bundledStdlib)
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "SamProperty",
                emit: .library, outputPath: artifact.path, includeStdlib: false,
                stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addDeclarations(producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        let path = "/virtual/sam-property-reference.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addDeclarations(ctx) }
        let near = "val V.item: String get() = \"near\"\n"
        let declaration = switch mode {
        case "bound": near + "fun interface Supplier { fun get(): Int }\nfun ref(v: V): Supplier = Supplier(v::item)"
        case "unbound": near + "fun interface Supplier { fun get(v: V): Int }\nfun ref(): Supplier = Supplier(V::item)"
        case "matchingNear": near + "fun interface Supplier { fun get(): String }\nfun ref(v: V): Supplier = Supplier(v::item)"
        case "genericExplicit": near + "fun interface Supplier<T> { fun get(): T }\nfun ref(v: V): Supplier<Int> = Supplier<Int>(v::item)"
        case "wrong": near + "fun interface Supplier { fun get(): Boolean }\nfun ref(v: V): Supplier = Supplier(v::item)"
        case "arity": near + "fun interface Supplier { fun get(v: V): Int }\nfun ref(v: V): Supplier = Supplier(v::item)"
        case "function": "fun interface Supplier { fun get(): Int }\nfun number(): Int = 7\nfun ref(): Supplier = Supplier(::number)"
        case "wrongFunction": "fun interface Supplier { fun get(): Int }\nfun number(): String = \"bad\"\nfun ref(): Supplier = Supplier(::number)"
        case "nominalWrong": "class C(val item: String)\nfun interface Supplier { fun get(): Int }\nfun ref(v: C): Supplier = Supplier(v::item)"
        case "topLevel": "val top: Int get() = 7\nfun interface Supplier { fun get(): Int }\nfun ref(): Supplier = Supplier(::top)"
        default: "class C(val item: Int)\nfun interface Supplier { fun get(): Int }\nfun ref(v: C): Supplier = Supplier(v::item)"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(("package app\nimport lib.*\n" + declaration).utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let reference = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        if ["wrong", "arity", "wrongFunction", "nominalWrong"].contains(mode) {
            #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            if mode != "wrongFunction" {
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
                #expect(!sema.bindings.isSamConversion(reference))
            }
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let target = switch mode {
        case "matchingNear": "app.item"
        case "function": "app.number"
        case "nominalProperty": "app.C.item"
        case "topLevel": "app.top"
        default: "lib.item"
        }
        #expect(sema.bindings.identifierSymbol(for: reference) == ctx.symbol(target))
        #expect(sema.bindings.isUnboundCallableRef(reference) == (mode == "unbound"))
        #expect(sema.bindings.isSamConversion(reference))
        let interface = try #require(sema.bindings.samInterfaceType(for: reference))
        #expect(sema.bindings.exprType(for: reference) == interface)
        guard case let .classType(nominal) = sema.types.kind(of: interface),
              case let .functionType(function) = sema.types.kind(of: try #require(sema.bindings.samUnderlyingFunctionType(for: reference))) else {
            Issue.record("Expected actual SAM interface and underlying callable types")
            return
        }
        #expect(nominal.classSymbol == ctx.symbol("app.Supplier"))
        #expect(function.params.count == (mode == "unbound" ? 1 : 0))
        let value = sema.types.displayName(of: function.returnType, symbols: sema.symbols, interner: ctx.interner)
        #expect(value == (mode == "matchingNear" ? "String" : "Int"))
    }

    private let expected = "12\ngetters:1\n13\n14\nsum:15\n24\n26\n13\n6\n7\n22\n32\ngeneric\nnull\ngetters:4\n8\ngetters:5\n3\nreceiver\ngetter\nargument\n12\n16\n19\n8\n42\n9\n42\nthrowing-getter\ngetter\nthrowing-argument\nargument\ngetters:6\ninvoke\n12\n"
    private func fixture() throws -> String {
        let repository = backendIntegrationRepositoryRoot(from: #filePath)
        return try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/nominal_callable_property_invocation.kt"), encoding: .utf8)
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
        try ("package callbacks\n" + source[..<main.lowerBound]).write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NominalAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import callbacks.*\n" + source[main.lowerBound...]).write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NominalConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let execution = try CommandRunner.run(executable: output, arguments: [])
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout == expected)
    }


    @Test(arguments: ["notOperator", "nullable", "privateInvoke", "privateMemberInvoke", "ambiguousLambdaReturn", "ambiguousNumericOverload", "privateGetter", "wrongArgument", "wrongArity", "unknownName", "spread", "typeArguments", "missingImport"])
    func invalidPropertyInvocationsStayRejected(_ mode: String) throws {
        let api = "/virtual/api.kt"
        let input = "/virtual/consumer.kt"
        let action: String = switch mode {
        case "notOperator": "class Action { fun invoke(x: Int): Int = x }"
        case "privateInvoke", "privateMemberInvoke": "class Action { private operator fun invoke(x: Int): Int = x }"
        case "ambiguousLambdaReturn": """
        class Action {
            @kotlin.jvm.JvmName("invokeInt") operator fun invoke(block: () -> Int): Int = 1
            @kotlin.jvm.JvmName("invokeString") operator fun invoke(block: () -> String): Int = 2
        }
        """
        case "ambiguousNumericOverload": "class Action { operator fun invoke(x: Byte): Int = 1; operator fun invoke(x: Long): Int = 2 }"
        default: "class Action { operator fun invoke(x: Int): Int = x }"
        }
        let isMember = ["privateMemberInvoke", "ambiguousLambdaReturn", "ambiguousNumericOverload"].contains(mode)
        let declaration = isMember ? "" : mode == "nullable" ? "val H.callback: Action? get() = null"
            : "\(mode == "privateGetter" ? "private " : "")val H.callback: Action get() = Action()"
        let call: String = switch mode {
        case "privateMemberInvoke": "H(Action()).callback(1)"
        case "ambiguousLambdaReturn": "H(Action()).callback { 42 }"
        case "ambiguousNumericOverload": "H(Action()).callback(1)"
        case "wrongArgument": "H().callback(\"bad\")"
        case "wrongArity": "H().callback(1, 2)"
        case "unknownName": "H().callback(unknown = 1)"
        case "spread": "H().callback(*intArrayOf(1))"
        case "typeArguments": "H().callback<String>(1)"
        default: "H().callback(1)"
        }
        let imports = mode == "missingImport" ? "import callbacks.H" : "import callbacks.*"
        let owner = isMember ? "class H(val callback: Action)" : "class H"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "InvalidNominal", inputs: [api, input], outputPath: "/tmp/invalid-nominal", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath()
        ), inMemorySources: [
            api: Data(("package callbacks\n" + owner + "\n" + action + "\n" + declaration).utf8),
            input: Data((imports + "\nfun main() { println(\(call)) }").utf8)
        ]).context
        #expect(context.diagnostics.hasError, "\(mode): \(context.diagnostics.diagnostics)")
        if ["ambiguousLambdaReturn", "ambiguousNumericOverload"].contains(mode) {
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" })
        }
    }

    @Test(arguments: ["ambiguousLambda", "inapplicableArgument"])
    func extensionInvokeDiagnosticsRemainOverloadDiagnostics(_ mode: String) throws {
        let api = "/virtual/api.kt"
        let input = "/virtual/consumer.kt"
        let invokes = mode == "ambiguousLambda" ? """
        @kotlin.jvm.JvmName("invokeInt") operator fun I.invoke(block: () -> Int): String = "int"
        @kotlin.jvm.JvmName("invokeString") operator fun I.invoke(block: () -> String): String = "string"
        """ : "operator fun I.invoke(value: Int): String = value.toString()"
        let call = mode == "ambiguousLambda" ? "H.value { 42 }" : "H.value(\"bad\")"
        let expectedCode = mode == "ambiguousLambda" ? "KSWIFTK-SEMA-0003" : "KSWIFTK-SEMA-0002"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "ExtensionInvokeDiagnostics", inputs: [api, input], outputPath: "/tmp/extension-invoke-diagnostics",
            emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath()
        ), inMemorySources: [
            api: Data(("interface I\nclass C : I\nobject H { val value = C() }\n" + invokes).utf8),
            input: Data(("fun main() { println(\(call)) }").utf8)
        ]).context
        #expect(context.diagnostics.diagnostics.contains { $0.code == expectedCode }, "\(mode): \(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test(arguments: ["ambiguous", "inapplicable"])
    func extensionInvokeCandidatesKeepTheirDiagnostics(_ mode: String) throws {
        let source: String = switch mode {
        case "ambiguous":
            """
            interface Left
            interface Right
            class Both : Left, Right
            operator fun Left.invoke(): Int = 1
            operator fun Right.invoke(): Int = 2
            class Holder(val value: Both)
            fun main() { Holder(Both()).value() }
            """
        default:
            """
            interface Action
            class Target : Action
            operator fun Action.invoke(value: Int): Int = value
            class Holder(val value: Target)
            fun main() { Holder(Target()).value() }
            """
        }
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "InvalidPropertyExtensionInvoke", inputs: ["/virtual/main.kt"],
            outputPath: "/tmp/invalid-property-extension-invoke", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath()
        ), inMemorySources: ["/virtual/main.kt": Data(source.utf8)]).context
        #expect(context.diagnostics.hasError, "\(mode): \(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
        if mode == "ambiguous" {
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" })
        }
    }
}

@Suite
struct ImplicitExtensionPropertyGetterRankingTests {
    private func declarations(reverse: Bool) -> String {
        let properties = [
            "val Parent.label:Int get()=1",
            "val Child.label:String get()=\"child\"",
            "val Left.ambiguous:String get()=\"left\"",
            "val Right.ambiguous:String get()=\"right\"",
            "val <T> T.genericLabel:Int get()=1",
            "val Carrier.genericLabel:String get()=\"nominal\"",
        ]
        return """
            interface Parent
            interface Child:Parent
            class Both:Child
            class Owner(val label:Boolean):Child
            interface Left
            interface Right
            class Diamond:Left,Right
            class Carrier
            \((reverse ? Array(properties.reversed()) : properties).joined(separator: "\n"))
            """
    }

    private let valid = """
        fun Both.pick():String=label
        fun direct(x:Both):String=x.label
        fun safe(x:Both?):String?=x?.label
        fun Carrier.genericPick():String=genericLabel
        fun genericDirect(x:Carrier):String=x.genericLabel
        fun genericSafe(x:Carrier?):String?=x?.genericLabel
        fun <T> T.genericControl():Int=genericLabel
        fun Owner.nominal():Boolean=label
        fun Both.shadow():Boolean { val label=true; return label }
        """
    private let invalid = """
        fun Diamond.pick():String=ambiguous
        """

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)], [false, true])
    func actualGetterRankingRespectsImplicitReceiver(importedAndOrder: (Bool, Bool), ambiguous: Bool) throws {
        let (imported, reverse) = importedAndOrder
        let declarations = declarations(reverse: reverse)
        let consumer = ambiguous ? invalid : valid
        func check(_ context: CompilationContext, prefix: [String]) throws {
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let interner = context.interner
            let diagnostics = context.diagnostics.diagnostics.filter { $0.severity == .error }
            let nameReads = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
                guard case let .nameRef(name, _) = expression,
                      ["label", "genericLabel", "ambiguous"].contains(interner.resolve(name))
                else { return nil }
                return ExprID(rawValue: Int32(index))
            }
            if ambiguous {
                #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0003"], "\(diagnostics)")
                let properties = Set(sema.symbols.lookupAll(fqName: (prefix + ["ambiguous"]).map(interner.intern)))
                #expect(nameReads.allSatisfy { read in
                    sema.bindings.identifierSymbol(for: read).map { !properties.contains($0) } ?? true
                })
                return
            }
            try #require(diagnostics.isEmpty, "\(diagnostics)")
            for (owner, name) in [("Child", "label"), ("Carrier", "genericLabel")] {
                let nominal = try #require(sema.symbols.lookup(fqName: (prefix + [owner]).map(interner.intern)))
                let selected = try #require(sema.symbols.lookupAll(fqName: (prefix + [name]).map(interner.intern)).first {
                    guard let receiver = sema.symbols.extensionPropertyReceiverType(for: $0),
                          case let .classType(cls) = sema.types.kind(of: receiver)
                    else { return false }
                    return cls.classSymbol == nominal
                })
                let reads = nameReads.filter { sema.bindings.identifierSymbol(for: $0) == selected }
                #expect(reads.count == 1)
                #expect(reads.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
                let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: selected))
                #expect(sema.bindings.extensionPropertyGetterCalls.values.filter {
                    $0.chosenCallee == getter && $0.parameterMapping.isEmpty
                }.count == 2)
            }
            let owner = try #require(sema.symbols.lookup(fqName: (prefix + ["Owner", "label"]).map(interner.intern)))
            #expect(nameReads.filter { sema.bindings.identifierSymbol(for: $0) == owner }.count == 1)
            let generic = try #require(sema.symbols.lookupAll(fqName: (prefix + ["genericLabel"]).map(interner.intern)).first {
                guard let receiver = sema.symbols.extensionPropertyReceiverType(for: $0),
                      case .typeParam = sema.types.kind(of: receiver) else { return false }
                return true
            })
            let genericReads = nameReads.filter { sema.bindings.identifierSymbol(for: $0) == generic }
            #expect(genericReads.count == 1)
            #expect(genericReads.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.intType })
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
        let library = directory.appendingPathComponent("GetterRanking.kklib")
        try withTemporaryFile(contents: "package adapters\n" + declarations) { input in
            let options = CompilerOptions(moduleName: "GetterRanking", inputs: [input],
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
}
