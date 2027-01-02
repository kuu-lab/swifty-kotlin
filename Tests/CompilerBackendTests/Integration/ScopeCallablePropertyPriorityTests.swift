import Foundation
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ScopeCallablePropertyPriorityTests {
    @Test(arguments: [false, true], ["alias", "concrete", "unbound", "label", "shadow", "cinteropAlias", "cinteropConcrete", "wrongAlias", "wrongConcrete"])
    func genericExtensionPropertyReferencesSpecializeActualReceiver(imported: Bool, mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("BoundProperty.kklib")
        let cinterop = mode.hasPrefix("cinterop")
        func addDeclarations(_ ctx: CompilationContext) throws {
            if cinterop {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for suffix in ["/internal/Annotations.kt", "/cinterop/VariablePointer.kt", "/cinterop/GenericPrimitiveVars.kt"] {
                    let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
                    _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
                }
            } else {
                _ = ctx.sourceManager.addFile(path: "__bundled_model/Bound.kt", contents: Data("""
                    package model
                    open class V
                    class B<T> : V()
                    typealias BV = B<Int>
                    class P<T : V>(val x: T)
                    val <T : V> T.item: P<T> get() = P(this)
                    val V.label: Int get() = 42
                    class Other(val item: Int)
                    """.utf8), origin: .bundledStdlib)
            }
        }
        if imported {
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "BoundProperty", emit: .library,
                outputPath: artifact.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addDeclarations(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/bound-property-reference.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], emit: .llvmIR,
            outputPath: directory.appendingPathComponent("reference.ll").path, includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { try addDeclarations(ctx) }
        let declaration = switch mode {
        case "alias": "fun ref(v: BV): () -> P<BV> = v::item"
        case "concrete": "fun ref(v: B<Int>): () -> P<B<Int>> = v::item"
        case "unbound": "fun ref(): (B<Int>) -> P<B<Int>> = B<Int>::item"
        case "label": "fun ref(v: B<Int>): () -> Int = v::label"
        case "shadow": "fun ref(v: Other): () -> Int = v::item"
        case "cinteropAlias": "fun ref(v: BooleanVar): () -> CPointer<BooleanVar> = v::ptr"
        case "wrongAlias": "fun ref(v: BV): () -> P<B<String>> = v::item"
        case "wrongConcrete": "fun ref(v: B<Int>): () -> P<B<String>> = v::item"
        default: "fun ref(v: BooleanVarOf<Boolean>): () -> CPointer<BooleanVarOf<Boolean>> = v::ptr"
        }
        let imports = cinterop ? """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            """ : "import model.*"
        _ = ctx.sourceManager.addFile(path: path, contents: Data((imports + "\n" + declaration).utf8))
        try runToKIR(ctx)
        if mode.hasPrefix("wrong") {
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0469"])
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expression = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        let propertyName = cinterop ? "kotlinx.cinterop.ptr" : mode == "label" ? "model.label" : mode == "shadow" ? "model.Other.item" : "model.item"
        let property = try #require(ctx.symbol(propertyName))
        #expect(sema.bindings.identifierSymbol(for: expression) == property)
        #expect(sema.bindings.isUnboundCallableRef(expression) == (mode == "unbound"))
        guard case let .callableRef(receiver?, _, _) = ast.arena.expr(expression) else {
            Issue.record("Expected explicit receiver")
            return
        }
        let receiverType = try #require(sema.bindings.exprType(for: receiver))
        let referenceType = try #require(sema.bindings.exprType(for: expression))
        guard case let .functionType(functionType) = sema.types.kind(of: referenceType) else {
            Issue.record("Expected contextual function type")
            return
        }
        #expect(functionType.params == (mode == "unbound" ? [receiverType] : []))
        if mode == "label" || mode == "shadow" {
            #expect(functionType.returnType == sema.types.intType)
            return
        }
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let binding = try #require(sema.bindings.callableReferenceBinding(for: expression))
        #expect(binding.chosenCallee == getter)
        #expect(binding.substitutedTypeArguments == [receiverType])
        guard case let .classType(resultType) = sema.types.kind(of: functionType.returnType) else {
            Issue.record("Expected instantiated result")
            return
        }
        #expect(resultType.classSymbol == ctx.symbol(cinterop ? "kotlinx.cinterop.CPointer" : "model.P"))
        #expect(resultType.args == [.invariant(receiverType)])

        let kir = try #require(ctx.kir)
        let ref = try findKIRFunction(named: "ref", in: kir, interner: ctx.interner)
        if mode != "unbound" {
            let parameter = try #require(ref.params.first)
            #expect(ref.params.count == 1)
            #expect(ref.body.contains {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0,
                      ctx.interner.resolve(callee) == "kk_array_set", args.count == 3
                else { return false }
                return kir.arena.expr(args[2]) == .symbolRef(parameter.symbol)
            })
        }
        let getterThunk = try #require(findAllKIRFunctions(in: kir).first {
            ctx.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_" + String(property.rawValue))
        })
        #expect(getterThunk.params.count == 1)
        #expect(getterThunk.body.contains {
            guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
            return symbol == getter && args.count == 1
        })
        if cinterop {
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
            let calls = llvm.split(separator: "\n").filter { $0.contains("call") && $0.contains("@kk_cvar_ptr(") }
            #expect(!calls.isEmpty)
            #expect(calls.allSatisfy { line in
                guard let start = line.range(of: "@kk_cvar_ptr(")?.upperBound,
                      let end = line[start...].firstIndex(of: ")") else { return false }
                let operands = line[start..<end]
                return operands.hasPrefix("i64 ") && !operands.contains(",")
            })
        }
    }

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

    @Test(arguments: [false, true], [
        "inapplicableBound", "inapplicableUnbound", "nearBound", "localNonextension", "directControl",
        "nearApplicableControl", "qualifiedDirect", "qualifiedInapplicable", "explicitAliasDirect",
        "explicitAliasInapplicable", "privateHidden", "privateLocal",
    ])
    func propertyReferenceLookupSkipsReceiverInapplicableTiers(imported: Bool, mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ReferenceScope.kklib")
        let model = """
            package lib
            class V(val n: Int)
            class Other
            val V.item: Int get() = n
            private val V.hidden: Int get() = n
            """
        func addModel(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_lib/Model.kt", contents: Data(model.utf8), origin: .bundledStdlib)
        }
        if imported {
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [], moduleName: "ReferenceScope", emit: .library,
                outputPath: artifact.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addModel(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/property-reference-scope.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addModel(ctx) }
        let declaration = switch mode {
        case "inapplicableBound": "val Other.item: String get() = \"near\"\nfun ref(v: V): () -> Int = v::item"
        case "inapplicableUnbound": "val Other.item: String get() = \"near\"\nfun ref(): (V) -> Int = V::item"
        case "nearBound": "val Other.item: String get() = \"near\"\nfun ref(v: Other): () -> String = v::item"
        case "localNonextension": "fun ref(v: V): () -> Int { val item = 0; return v::item }"
        case "nearApplicableControl": "val V.item: String get() = \"near\"\nfun ref(v: V): () -> String = v::item"
        case "qualifiedDirect": "fun ref(): (V) -> Int = lib.V::item"
        case "qualifiedInapplicable": "val Other.item: String get() = \"near\"\nfun ref(): (V) -> Int = lib.V::item"
        case "explicitAliasDirect": "import lib.item as aliasItem\nfun ref(v: V): () -> Int = v::aliasItem"
        case "explicitAliasInapplicable": "import lib.item as aliasItem\nval Other.aliasItem: String get() = \"near\"\nfun ref(v: V): () -> Int = v::aliasItem"
        case "privateHidden": "fun ref(v: V): () -> Int = v::hidden"
        case "privateLocal": "private val V.localProperty: Int get() = n\nfun ref(v: V): () -> Int = v::localProperty"
        default: "fun ref(v: V): () -> Int = v::item"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(("package app\nimport lib.*\n" + declaration).utf8))
        try runSema(ctx)
        if mode == "privateHidden" {
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let reference = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        let expectedProperty = switch mode {
        case "nearBound", "nearApplicableControl": "app.item"
        case "privateLocal": "app.localProperty"
        default: "lib.item"
        }
        let property = try #require(ctx.symbol(expectedProperty))
        #expect(sema.bindings.identifierSymbol(for: reference) == property)
        #expect(sema.bindings.callableRefKind(for: reference) == .propertyRef)
        #expect(sema.bindings.isUnboundCallableRef(reference) == ["inapplicableUnbound", "qualifiedDirect", "qualifiedInapplicable"].contains(mode))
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



    @Test(arguments: [false, true], ["alias", "chain", "renamed", "concrete", "shadow", "label", "primitiveSpelling", "builtin", "qualified", "qualifiedChain", "qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow", "qualifiedClassLiteral", "qualifiedPrivate"])
    func ordinaryZeroArgumentAliasReferences(imported: Bool, mode: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("AliasModel.kklib")
        let declarations = """
            package model
            open class V
            class B<T> : V()
            typealias BV = B<Int>
            typealias Chain = BV
            private typealias Hidden = BV
            class P<T : V>(val x: T)
            val <T : V> T.item: P<T> get() = P(this)
            val V.label: Int get() = 42
            class Other(val item: Int)
            class Holder(val BV: Other)
            """
        func addDeclarations(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: "__bundled_model/Model.kt", contents: Data(declarations.utf8), origin: .bundledStdlib)
        }
        if imported {
            let ctx = makeCompilationContext(inputs: [], moduleName: "AliasModel", emit: .library, outputPath: artifact.path,
                includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            addDeclarations(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/alias-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { addDeclarations(ctx) }
        let declaration = switch mode {
        case "alias": "fun ref(): (BV) -> P<BV> = BV::item"
        case "chain": "fun ref(): (Chain) -> P<Chain> = Chain::item"
        case "renamed": "fun ref(): (Imported) -> P<Imported> = Imported::item"
        case "concrete": "fun ref(): (B<Int>) -> P<B<Int>> = B<Int>::item"
        case "shadow": "fun ref(BV: Other): () -> Int = BV::item"
        case "primitiveSpelling": """
            typealias Int = B<kotlin.Int>
            val <T : V> T.plus: P<T> get() = P(this)
            fun ref(): (Int) -> P<Int> = Int::plus
            """
        case "builtin": "fun ref(): (Int, Int) -> Int = Int::plus"
        case "qualified": "fun ref(): (BV) -> P<BV> = model.BV::item"
        case "qualifiedChain": "fun ref(): (Chain) -> P<Chain> = model.Chain::item"
        case "qualifiedConcrete": "fun ref(): (Other) -> Int = model.Other::item"
        case "qualifiedShadow": "fun ref(model: Holder): () -> Int = model.BV::item"
        case "qualifiedImplicitShadow": "class Consumer(val model: Holder) { fun ref(): () -> Int = model.BV::item }"
        case "qualifiedClassLiteral": "fun ref() = model.Other::class"
        case "qualifiedPrivate": "fun ref(): (BV) -> P<BV> = model.Hidden::item"
        default: "fun ref(): (BV) -> Int = BV::label"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            package app
            import model.*
            import model.BV
            import model.BV as Imported
            \(declaration)
            """.utf8))
        try runSema(ctx)
        if mode == "qualifiedPrivate" {
            #expect(ctx.diagnostics.hasError)
            if !imported {
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" })
            }
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expression = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        if mode == "qualifiedClassLiteral" {
            let resolved = try #require(sema.bindings.classRefTargetType(for: expression))
            guard case let .classType(type) = sema.types.kind(of: resolved) else {
                Issue.record("Expected concrete class-literal target")
                return
            }
            #expect(type.classSymbol == ctx.symbol("model.Other"))
            return
        }
        if mode == "builtin" {
            #expect(sema.bindings.primitiveOperatorCallableRef(for: expression) == .add)
            return
        }
        let fqName = switch mode {
        case "shadow", "qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow": "model.Other.item"
        case "label": "model.label"
        case "primitiveSpelling": "app.plus"
        default: "model.item"
        }
        let property = try #require(ctx.symbol(fqName))
        #expect(sema.bindings.identifierSymbol(for: expression) == property)
        if ["qualifiedConcrete", "qualifiedShadow", "qualifiedImplicitShadow"].contains(mode) {
            #expect(sema.bindings.isUnboundCallableRef(expression) == (mode == "qualifiedConcrete"))
            return
        }
        if mode != "shadow" && mode != "label" {
            let binding = try #require(sema.bindings.callableReferenceBinding(for: expression))
            #expect(binding.chosenCallee == sema.symbols.extensionPropertyGetterAccessor(for: property))
            guard case let .callableRef(receiver?, _, _) = ast.arena.expr(expression) else {
                Issue.record("Expected an explicit classifier receiver")
                return
            }
            let resolved = try #require(sema.bindings.exprType(for: receiver))
            #expect(binding.substitutedTypeArguments == [resolved])
            guard case let .classType(type) = sema.types.kind(of: resolved) else {
                Issue.record("Expected specialized B<Int>")
                return
            }
            #expect(type.classSymbol == ctx.symbol("model.B"))
            #expect(type.args == [.invariant(sema.types.intType)])
        }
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
            let context = try semaContext(
                from: declarations + "\n" + consumer,
                expecting: shouldReject ? [.error("KSWIFTK-SEMA-DSLMARKER", count: 3)] : [],
                bundledStdlibFiles: ["kotlin/DslMarker.kt"]
            )
            try check(context, prefix: [])
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("DslProperty.kklib")
        try withTemporaryFile(contents: "package adapters\n" + declarations) { input in
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [input], moduleName: "DslProperty", emit: .library, outputPath: library.path
            )
            let marker = try #require(BundledStdlib.bundledStdlibSources().first { $0.path == "__bundled_kotlin/DslMarker.kt" })
            _ = producer.sourceManager.addFile(path: marker.path, contents: marker.contents, origin: .bundledStdlib)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.errorDiagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.errorDiagnostics)")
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
            """, expecting: [.error("KSWIFTK-SEMA-0026")], bundledStdlibFiles: ["kotlin/DslMarker.kt"])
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
