@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericSuspendNullableReturnInferenceTests {
    @Test
    func nestedNullableCoroutineResultsRetainTheirInferredType() throws {
        let source = """
        import kotlinx.coroutines.*

        suspend fun <T> wrap(block: suspend () -> T): T? =
            withTimeoutOrNull(50L) { block() }

        fun blockingProbe() {
            val blocking = runBlocking { withTimeoutOrNull(50L) { "x" } }
        }

        suspend fun probe() {
            val timed = withTimeout(5000) { withTimeoutOrNull(50L) { "x" } }
            val nullableTimed = withTimeoutOrNull(5000) { withTimeoutOrNull(50L) { "x" } }
            val scoped = coroutineScope { withTimeoutOrNull(50L) { "x" } }
            val supervised = supervisorScope { withTimeoutOrNull(50L) { "x" } }
            val switched = withContext(Dispatchers.Default) { withTimeoutOrNull(50L) { "x" } }
            val explicit: String? = withTimeout(5000) { withTimeoutOrNull(50L) { "x" } }
            val nullOnly = withTimeout(5000) { withTimeoutOrNull(50L) { null } }
            val nullableBody = withTimeout(5000) { withTimeoutOrNull(50L) { null as String? } }
            val wrapped = wrap { "x" }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["blocking", "timed", "nullableTimed", "scoped", "supervised", "switched", "explicit", "nullableBody", "wrapped"])
        // The arena also contains the bundled stdlib, whose own locals can
        // collide by name (e.g. `wrapped` in kotlin/random/JavaUtilRandom.kt
        // binds kotlin.random.Random?), so only inspect decls in this file.
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        var checked = Set<String>()
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, initializer, _, _, _) = ast.arena.expr(expr),
                  let initializer,
                  ast.arena.exprRange(expr)?.start.file == sourceFile else { continue }
            let text = ctx.interner.resolve(name)
            if names.contains(text) {
                #expect(sema.bindings.exprType(for: initializer) == sema.types.makeNullable(sema.types.stringType))
                checked.insert(text)
            } else if text == "nullOnly" {
                #expect(sema.bindings.exprType(for: initializer) == sema.types.nullableNothingType)
                checked.insert(text)
            }
        }
        #expect(checked == names.union(["nullOnly"]))
    }

    @Test
    func withContextInfersBlockResultType() throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val typed: String = withContext(Dispatchers.Default) { "x" }
            val explicit: Int = withContext<Int>(Dispatchers.Default) { 1 }
            val nullable: String? = withContext(Dispatchers.Default) { null as String? }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        var checked = Set<String>()
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, initializer, _, _, _) = ast.arena.expr(expr),
                  let initializer,
                  ast.arena.exprRange(expr)?.start.file == sourceFile else { continue }
            let text = ctx.interner.resolve(name)
            switch text {
            case "typed":
                #expect(sema.bindings.exprType(for: initializer) == sema.types.stringType)
                checked.insert(text)
            case "explicit":
                #expect(sema.bindings.exprType(for: initializer) == sema.types.intType)
                checked.insert(text)
            case "nullable":
                #expect(sema.bindings.exprType(for: initializer) == sema.types.makeNullable(sema.types.stringType))
                checked.insert(text)
            default:
                break
            }
        }
        #expect(checked == ["typed", "explicit", "nullable"])
    }

    @Test(arguments: [
        "val result: String = withTimeout(5000) { withTimeoutOrNull(50L) { \"x\" } }",
        "val result: Int? = withTimeout(5000) { withTimeoutOrNull(50L) { \"x\" } }",
        "val result: String = withTimeoutOrNull(50L) { \"x\" }",
        "val result = withTimeout<String>(5000L) { null }",
    ])
    func incompatibleExpectedTypesAreStillRejected(statement: String) throws {
        let source = """
        import kotlinx.coroutines.*
        suspend fun probe() {
            \(statement)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected rejection of \(statement)")
    }
}

@Suite
struct GenericExtensionPropertyTypeCheckingTests {
    private func check(_ source: String) throws -> CompilationContext {
        let input = "/virtual/generic-property.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test(arguments: ["noReceiver", "returnOnly", "bound", "whereBound", "whereInlineBound", "whereAnnotatedBound", "functionArgument", "nominalArgument", "setterArgument", "nullableSetterBound", "nullableCompoundBound", "nullableIncrementBound", "leakedParameter", "variance", "duplicate", "whereType", "localReified", "localBounds", "erasedReifiedArgument", "inlineAnnotation", "partlyInline"])
    func invalidGenericPropertiesRemainRejected(_ mode: String) throws {
        let body: String = switch mode {
        case "noReceiver": "val <T> bad: T get() = null"
        case "returnOnly": "val <T, U> Box<T>.bad: U? get() = null"
        case "bound": "val <T : Any> Box<T>.bounded: T get() = value\nfun bad(box: Box<String?>) = box.bounded"
        case "whereBound": "val <T> Box<T>.bounded: T where T : Any get() = value\nfun bad(box: Box<String?>) = box.bounded"
        case "whereInlineBound": "val <T> Box<T>.bounded: T where T : Any inline get() = value\nfun bad(box: Box<String?>) = box.bounded"
        case "whereAnnotatedBound": "annotation class A\nval <T> Box<T>.bounded: T where T : Any @A get() = value\nfun bad(box: Box<String?>) = box.bounded"
        case "functionArgument": "val <T> Box<T>.callback: (T) -> T get() = { it }\nfun bad(box: Box<String>) = box.callback(1)"
        case "nominalArgument": "class Action<T> { operator fun invoke(value: T): T = value }\nval <T> Box<T>.callback: Action<T> get() = Action<T>()\nfun bad(box: Box<String>) = box.callback(1)"
        case "setterArgument": "var <T> Box<T>.entry: T get() = value; set(v) { value = v }\nfun bad(box: Box<String>) { box.entry = 1 }"
        case "nullableSetterBound": "var <T : Any> T.n: Int get() = 0; set(v) {}\nfun bad(s: String?) { s.n = 1 }"
        case "nullableCompoundBound": "var <T : Any> T.n: Int get() = 0; set(v) {}\nfun bad(s: String?) { s.n += 1 }"
        case "nullableIncrementBound": "var <T : Any> T.n: Int get() = 0; set(v) {}\nfun bad(s: String?) { s.n++ }"
        case "leakedParameter": "val <T> Box<T>.entry: T get() = value\nfun bad(value: T) = value"
        case "variance": "val <out T> Box<T>.entry: T get() = value"
        case "localBounds": "fun bad() { val p = object { val <T> T.bad: Int? where T : Int, T : String get() = null } }"
        case "erasedReifiedArgument": "inline val <reified T> T.kind: (Any) -> Boolean get() = { it is T }\nfun <U> bad(u: U): Boolean = u.kind(1)"
        case "inlineAnnotation": "annotation class inline\nval <reified T> T.kind: (Any) -> Boolean\n    @inline get() = { it is T }"
        case "partlyInline": "var <reified T> Box<T>.entry: T\n    inline get() = value\n    set(v) { value = v }"
        case "localReified": """
        fun bad() {
            val p = object {
                val <reified T> T.kind: (Any) -> Boolean get() = { it is T }
                fun use(): Boolean = 1.kind(1)
            }
            p.use()
        }
        """
        case "whereType": "class where\nval wrong: where = 1"
        default: "val <T, T> Box<T>.entry: T get() = value"
        }
        let context = try check("class Box<T>(var value: T)\n" + body)
        #expect(context.diagnostics.hasError, "\(mode): \(context.diagnostics.diagnostics)")
        if ["localReified", "erasedReifiedArgument", "inlineAnnotation", "partlyInline"].contains(mode) {
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0020" })
        }
        if mode == "localBounds" {
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0305" })
        }
        if ["noReceiver", "returnOnly", "variance", "duplicate"].contains(mode) {
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0005" })
        }
    }

    @Test
    func getterAndSetterCanUseTheirOwnTypeParameters() throws {
        let context = try check("""
        class Box<T>(var value: T)
        fun <T> identity(value: T): T = value
        var <T> Box<T>.entry: T
            get() = identity<T>(value)
            set(v) { value = identity<T>(v) }
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func propertyTypeParameterCanOccurInReceiverThroughAnUpperBound() throws {
        let context = try check("""
        class Tuple<A>(val item: A)
        val <T, A : T> Tuple<A>.components: T get() = item
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func propertyTypeParametersMayOccurInContextReceivers() throws {
        let context = try check("""
        class C<Z> {
            context(x: X, y: Y)
            var <X, Y> ctx: X
                get() = x
                set(v) {}
        }
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func propertyTypeParameterAbsentFromReceiverAndBoundsIsRejected() throws {
        let context = try check("""
        class Tuple<A>(val item: A)
        val <T, A> Tuple<A>.components: T? get() = null
        """)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0005" })
    }

    @Test
    func nullableReceiverIsValidWithoutANonNullBound() throws {
        let context = try check("""
        var <T> T.n: Int get() = 0; set(v) {}
        fun valid(s: String?) { s.n = 1; s.n += 1; s.n++ }
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

/// KUU-2318: generic constructor result parameters are inferred from the
/// concrete return type of a function-typed lambda argument.
@Suite
struct GenericConstructorLambdaResultInferenceTests {
    @Test
    func infersGenericConstructorResultFromGeneratedTupleLambdaReturns() throws {
        let ctx = try makeTestContext(Self.generatedSources)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func rejectsAnInputOnlyConstructorTypeParameterWithoutEvidence() throws {
        let ctx = try makeTestContext([
            """
            package kuu2318.uninferred
            class Holder<T>(val action: (T) -> Unit)
            fun sample() { val holder = Holder { value -> Unit } }
            """,
        ], expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" })
    }

    private static let generatedSources = [generatedSource(arity: 3)]

    private static func generatedSource(arity: Int) -> String {
        let typeParameters = (0..<arity).map { "T\($0)" }
        let tuple2Parameters = Array(typeParameters.prefix(2))
        let tupleArguments = typeParameters.joined(separator: ", ")
        let tupleProperties = typeParameters.enumerated().map { index, type in
            "val value\(index): \(type)"
        }.joined(separator: ", ")
        let reifiedParameters = typeParameters.map { "reified \($0)" }.joined(separator: ", ")
        let casts = typeParameters.enumerated().map { index, type in
            "it[\(index)] as \(type)"
        }.joined(separator: ", ")
        let lastTypeParameter = typeParameters[arity - 1]

        return """
        package kuu2318.arity\(arity)

        data class Tuple2<\(tuple2Parameters.joined(separator: ", "))>(\(tuple2Parameters.enumerated().map { "val value\($0.offset): \($0.element)" }.joined(separator: ", ")))
        data class Tuple\(arity)<\(tupleArguments)>(\(tupleProperties))
        interface Parser<T>
        interface Items<T> {
            operator fun <U> plus(element: U): Items<T>
            operator fun get(index: Int): T
        }
        class AndCombinator<out R>(
            val consumersImpl: Items<Any?>,
            val transform: (Items<Any?>) -> R
        )

        inline fun <\(reifiedParameters)>
            AndCombinator<Tuple2<\(tuple2Parameters.joined(separator: ", "))>>.and\(arity)(p\(arity): Parser<\(lastTypeParameter)>) =
            AndCombinator(consumersImpl + p\(arity), {
                Tuple\(arity)(\(casts))
            })
        """
    }

    private func makeTestContext(
        _ sources: [String],
        expecting: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        return try semaContext(from: sources + ["package kotlin\nobject Unit"], expecting: expecting, includeStdlib: false)
    }
}

/// KUU-2180: an Elvis fallback with an empty vararg call can use the non-null
/// left-hand type to infer a still-unbound generic constructor argument.
@Suite
struct GenericConstructorElvisVarargInferenceTests {
    @Test
    func infersEmptyVarargFallbackFromElvisLeftHandType() throws {
        let ctx = try makeContext("""
        class List<out E>
        fun <E> listOf(vararg elements: E): List<E> = null as List<E>
        class Box<T>(val value: T?)
        fun <T> result(dv: List<T>?): Box<List<T>> = Box(dv ?: listOf())
        fun <T> explicitTypeArgument(dv: List<T>?): Box<List<T>> = Box(dv ?: listOf<T>())
        fun <T> withoutElvis(dv: List<T>?): Box<List<T>> = Box(listOf())
        fun strings(): List<String> = listOf("x")
        fun <T> concreteFallback(dv: List<T>?) = Box(dv ?: strings())
        """)
        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    private func makeContext(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

@Suite
struct InferenceTypeInputTests {
    private func analyze(prefix: String = "", suffix: String = "") throws -> CompilationContext {
        let path = "/virtual/inference-input/input.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let source = """
        \(prefix)
        interface Node<T : Node<T>>
        class Leaf : Node<Leaf>
        fun <T : Node<T>> echo(x: T): T = x
        \(suffix)
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return ctx
    }

    @Test
    func recursiveBoundsAndPhysicalSlotsRoundTripAcrossWorkers() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        let node = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Node")]))
        let leaf = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Leaf")]))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: node).first)
        let bound = try #require(sema.types.declaredUpperBounds(for: parameter).first)
        let nullableLeaf = sema.types.make(.classType(ClassType(classSymbol: leaf, nullability: .nullable)))
        let function = FunctionType(
            contextReceivers: [bound], receiver: nullableLeaf, params: [bound, nullableLeaf],
            returnType: bound, isSuspend: true, isCallableReference: true, nullability: .platformType,
            throws: [nullableLeaf]
        )
        let roots = [sema.types.make(.functionType(function)), bound, nullableLeaf, bound]
        let graph = try InferenceTypeInput.extract(roots: roots, types: sema.types, symbols: sema.symbols, interner: ctx.interner)
        let input = try JSONDecoder().decode(InferenceTypeInput.self, from: JSONEncoder().encode(graph.input))
        #expect(input == graph.input)
        #expect(input.roots.map { graph.sourceTypes[Int($0.rawValue)] } == roots)
        guard case let .functionType(mapped) = input.types[Int(input.roots[0].rawValue)],
              case let .classType(boundKind) = input.types[Int(input.roots[1].rawValue)],
              case let .invariant(recursive)? = boundKind.args.first,
              case let .typeParam(parameterKind) = input.types[Int(recursive.rawValue)],
              case let .classType(leafKind) = input.types[Int(input.roots[2].rawValue)] else {
            Issue.record("Expected function, F-bound and nullable class")
            return
        }
        #expect(mapped == FunctionType(
            contextReceivers: [input.roots[1]], receiver: input.roots[2], params: [input.roots[1], input.roots[2]],
            returnType: input.roots[1], isSuspend: true, isCallableReference: true, nullability: .platformType,
            throws: [input.roots[2]]
        ))
        let typeParameter = input.symbols[Int(parameterKind.symbol.rawValue)]
        #expect(typeParameter.bounds.contains(input.roots[1]))
        #expect(typeParameter.owner == boundKind.classSymbol)
        #expect(graph.sourceSymbols[Int(parameterKind.symbol.rawValue)] == parameter)
        #expect(leafKind.nullability == .nullable)
        let edge = try #require(input.symbols[Int(leafKind.classSymbol.rawValue)].supertypes.first { $0.symbol == boundKind.classSymbol })
        guard case let .invariant(argument)? = edge.arguments.first,
              case let .classType(edgeLeaf) = input.types[Int(argument.rawValue)] else {
            Issue.record("Expected Node<Leaf> supertype")
            return
        }
        #expect(edgeLeaf.classSymbol == leafKind.classSymbol)
        #expect(edgeLeaf.nullability == .nonNull)
        let worker = sema.types.makeSemaWorkerTypes()
        #expect(try InferenceTypeInput.extract(roots: roots, types: worker, symbols: sema.symbols, interner: ctx.interner).input == input)
    }

    @Test
    func functionParameterKeepsItsOwnScope() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        let echo = try #require(ctx.symbol("echo"))
        let signature = try #require(sema.symbols.functionSignature(for: echo))
        let graph = try InferenceTypeInput.extract(
            roots: [signature.returnType], types: sema.types, symbols: sema.symbols, interner: ctx.interner
        )
        guard case let .typeParam(parameter) = graph.input.types[0] else {
            Issue.record("Expected method type parameter")
            return
        }
        let owner = try #require(graph.input.symbols[Int(parameter.symbol.rawValue)].owner)
        #expect(graph.sourceSymbols[Int(owner.rawValue)] == echo)
    }

    @Test
    func localIndicesAreIndependentOfDeclarationAndInterningOrder() throws {
        func extract(_ ctx: CompilationContext) throws -> (SymbolID, InferenceTypeInput) {
            let sema = try #require(ctx.sema)
            let leaf = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Leaf")]))
            let root = sema.types.make(.classType(ClassType(classSymbol: leaf)))
            return (leaf, try InferenceTypeInput.extract(roots: [root], types: sema.types, symbols: sema.symbols, interner: ctx.interner).input)
        }
        let original = try extract(analyze())
        let shifted = try extract(analyze(prefix: "class Padding<P>(val p: P)"))
        #expect(original.0 != shifted.0)
        #expect(original.1 == shifted.1)
    }

    @Test
    func reorderingAnOverloadWithTheSameBinderNamePreservesTheInput() throws {
        let unrelated = "fun <T> echo(x: T, y: T): T = x"
        func capture(_ ctx: CompilationContext) throws -> InferenceTypeInput {
            let sema = try #require(ctx.sema)
            let overloads = sema.symbols.lookupAll(fqName: [ctx.interner.intern("echo")])
            let signatures = overloads.compactMap { sema.symbols.functionSignature(for: $0) }
            let function = try #require(signatures.first { $0.parameterTypes.count == 1 })
            return try InferenceTypeInput.extract(
                roots: [function.returnType], types: sema.types, symbols: sema.symbols, interner: ctx.interner
            ).input
        }
        let before = try capture(analyze(prefix: unrelated))
        let after = try capture(analyze(suffix: unrelated))
        #expect(before == after)
    }

    @Test
    func unknownReferencesAreDistinctFromRegisteredErrorType() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        func extract(_ id: TypeID) throws -> InferenceTypeInput {
            try InferenceTypeInput.extract(roots: [id], types: sema.types, symbols: sema.symbols, interner: ctx.interner).input
        }
        #expect(try extract(sema.types.errorType).types == [.error])
        #expect(throws: InferenceTypeInput.ExtractionError.unknownType(.invalid)) {
            try extract(.invalid)
        }
        let dangling = sema.types.make(.classType(ClassType(classSymbol: .invalid)))
        #expect(throws: InferenceTypeInput.ExtractionError.unknownSymbol(.invalid)) {
            try extract(dangling)
        }
    }
}

@Suite
struct InferenceReuseAfterUnrelatedErrorTests {
    @Test(arguments: [false, true], ["first()", "choose(first(), first())"])
    func recursiveDependencyDiagnosticSurvivesSpeculativeMemberCheck(
        declarationFirst: Bool, call: String
    ) throws {
        let caller = "class Caller { fun call() = \(call) }"
        let declarations = """
        fun choose(a: Any, b: Any): Any = a
        fun first() = second()
        fun second() = first()
        """
        let source = declarationFirst ? declarations + "\n" + caller : caller + "\n" + declarations
        let input = "/virtual/recursive-inference.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-INFER"
        })
    }

    // `.timeLimit` requires macOS 13+; the package floor is macOS 12, so the
    // trait expression must be type-checked under a macOS 13 context. On older
    // hosts the test is skipped; Linux and macOS 13+ run it normally.
    @available(macOS 13.0, *)
    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func sharedInferredDependenciesRemainBoundedAfterUnrelatedHeaderError(memberProperty: Bool) throws {
        let brokenPath = "/virtual/unrelated-header.kt"
        let healthyPath = "/virtual/shared-inference.kt"
        let context = makeCompilationContext(inputs: [brokenPath, healthyPath], includeStdlib: false)
        _ = context.sourceManager.addFile(
            path: brokenPath, contents: Data("fun unrelated(value: Missing) {}".utf8)
        )
        let functions = (1...28).reversed().map { level in
            let dependency = level == 1 ? "leaf" : "level\(level - 1)"
            return "fun level\(level)() = \(dependency)() + \(dependency)()"
        }.joined(separator: "\n") + "\nfun leaf() = \(memberProperty ? "base" : "1")"
        let source = memberProperty ? "class Shared { val base = 1\n\(functions)\n}" : functions
        _ = context.sourceManager.addFile(path: healthyPath, contents: Data(source.utf8))
        try runSema(context)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("Missing") })
        let sema = try #require(context.sema)
        let rootName = (memberProperty ? ["Shared", "level28"] : ["level28"]).map(context.interner.intern)
        let root = try #require(sema.symbols.lookup(fqName: rootName))
        #expect(sema.symbols.functionSignature(for: root)?.returnType == sema.types.intType)
    }

    @Test(arguments: [false, true])
    func failingPropertyStillReportsItsOwnDiagnostic(declarationFirst: Bool) throws {
        let caller = "fun read() = value"
        let declaration = "val value = missing()"
        let members = declarationFirst ? declaration + "\n" + caller : caller + "\n" + declaration
        let input = "/virtual/failing-property-inference.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data("class Holder {\n\(members)\n}".utf8))
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("missing")
        })
    }

    @Test
    func repeatedRecursivePropertyDependencyStillReportsError() throws {
        let input = "/virtual/recursive-property-inference.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data("""
        class Caller { fun call() = choose(first, first) }
        fun choose(a: Any?, b: Any?): Any? = a
        val first = second
        val second = first
        """.utf8))
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("Recursive")
        })
    }

    @Test(arguments: [false, true])
    func failingDependencyStillReportsItsOwnDiagnostic(declarationFirst: Bool) throws {
        let caller = "fun caller() = broken()"
        let declaration = "fun broken() = missing()"
        let source = declarationFirst ? declaration + "\n" + caller : caller + "\n" + declaration
        let input = "/virtual/failing-inference.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("missing")
        })
    }
}
