#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Testing
@testable import CompilerTestSupport

@Suite
struct ASTContextFunctionTypeTests {
    @Test
    func typedContextParameterScanRetainsBoundariesAndFailureShape() throws {
        let successes: [([UInt64], [Int], Int)] = [
            ([1, 2, 0, 3], [], 3),
            ([1, 2, 0, 4, 0, 3], [3], 5),
            ([1, 2, 0, 4, 3], [3], 4),
            ([1, 2, 0, 4, 0, 4, 3], [3, 5], 6),
            ([1, 2, 2, 0, 4, 0, 3, 4, 3], [7], 8),
            ([1, 2, 2, 0, 4, 0, 3, 4, 0, 3], [7], 9),
            ([1, 2, 0, 11, 0, 4, 0, 12, 3], [], 8),
            ([1, 2, 0, 11, 0, 4, 0, 11, 0, 12, 12, 4, 0, 3], [11], 13),
            ([1, 2, 0, 11, 0, 4, 12, 4, 3], [7], 8),
            ([1, 2, 2, 0, 11, 0, 3, 0, 11, 0, 4, 0, 12, 4, 0, 3], [13], 15),
            ([1, 2, 0, 11, 5, 0, 12, 0, 6, 0, 4, 0, 12, 4, 0, 3], [13], 15),
            ([1, 2, 0, 0, 11, 0, 4, 0, 12, 2, 0, 12, 0, 3, 0, 11, 0, 4, 0, 12, 4, 0, 3], [20], 22),
        ]
        for (tokens, commas, closeIndex) in successes {
            let scan = try #require(LeanParser.contextParamsScan(tokens: tokens))
            let outcome = try #require(scan)
            #expect(outcome.commas == commas)
            #expect(outcome.closeIndex == closeIndex)
        }
        let failures: [[UInt64]] = [
            [], [1, 2, 3], [1, 2, 4, 0, 3], [1, 2, 0, 4, 4, 3],
            [1, 2, 0, 4, 4, 0, 3], [1, 2, 0], [0, 2, 0, 3],
            [1, 2, 0, 11, 0, 4, 0, 3], [1, 2, 0, 11, 0, 4, 0, 12, 4, 4, 0, 3],
        ]
        for tokens in failures {
            let scan = try #require(LeanParser.contextParamsScan(tokens: tokens))
            #expect(scan == nil)
        }
    }

    private func renderedHandlerType(from source: String) throws -> String {
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let typeAliasDecl = try #require(firstTypeAliasDecl(named: "Handler", in: ast, interner: ctx.interner))
        let underlyingType = try #require(typeAliasDecl.underlyingType)
        return renderTypeRef(underlyingType, in: ast, interner: ctx.interner)
    }

    @Test(arguments: ["String?.() -> Int", "String? .() -> Int", "suspend String?.() -> Int", "suspend String? .() -> Int"])
    func testNullableFunctionReceiverIsNotANullableFunction(_ type: String) throws {
        let rendered = try renderedHandlerType(from: "typealias Handler = \(type)")
        #expect(rendered == type.replacingOccurrences(of: "? .", with: "?."))
    }

    @Test(arguments: [
        ("context(String,) () -> String", "context(String) () -> String"),
        ("context(String, Int,) () -> String", "context(String, Int) () -> String"),
        ("suspend context(String,) () -> String", "context(String) suspend () -> String"),
        ("context(String,) Int.() -> String", "context(String) Int.() -> String"),
        ("context(List<String>, (Int, String) -> Unit,) () -> String",
         "context(List<String>, (Int, String) -> Unit) () -> String"),
    ])
    func contextualFunctionTypeTrailingCommaPreservesCanonicalType(type: String, canonical: String) throws {
        let source = "typealias Handler = \(type)"
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let alias = try #require(firstTypeAliasDecl(named: "Handler", in: ast, interner: ctx.interner))
        let ref = try #require(alias.underlyingType)
        let (canonicalAST, canonicalContext) = try buildASTModule(
            from: "typealias Handler = \(canonical)", includeStdlib: false
        )
        #expect(!canonicalContext.diagnostics.hasError)
        let canonicalAlias = try #require(firstTypeAliasDecl(named: "Handler", in: canonicalAST, interner: canonicalContext.interner))
        let canonicalRef = try #require(canonicalAlias.underlyingType)
        #expect(renderTypeRef(ref, in: ast, interner: ctx.interner)
            == renderTypeRef(canonicalRef, in: canonicalAST, interner: canonicalContext.interner))
        try JVMSourceValidationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "context() () -> Unit",
        "context(,String) () -> Unit",
        "context(String,,) () -> Unit",
        "context(String,, Int) () -> Unit",
        "context(String, () -> Unit",
    ])
    func rejectsMalformedContextFunctionTypeCommaPrefixes(type: String) throws {
        let source = "typealias Handler = \(type)"
        let (_, astContext) = try buildASTModule(from: source, includeStdlib: false)
        #expect(astContext.diagnostics.hasError)
        let jvmContext = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(jvmContext)
        try JVMSourceValidationPhase().run(jvmContext)
        #expect(jvmContext.diagnostics.hasError)
    }

    @Test(arguments: [
        ("context(Map<String, Int>) () -> String", "context(Map<String, Int>) () -> String"),
        ("context(Map<String, List<Int>>, String) () -> String", "context(Map<String, List<Int>>, String) () -> String"),
        ("context(Map<String, Int,>, String,) () -> Unit", "context(Map<String, Int>, String) () -> Unit"),
        ("suspend context(Map<String, List<Int>>, String) () -> String", "context(Map<String, List<Int>>, String) suspend () -> String"),
        ("context(Map<String, Int>, String) Int.() -> String", "context(Map<String, Int>, String) Int.() -> String"),
        ("context(Map<String, (Int, String) -> Unit>, String) () -> Unit", "context(Map<String, (Int, String) -> Unit>, String) () -> Unit"),
        ("context(@Mark(1 < 2) Map<String, Int>, String) () -> Unit", "context(@Mark Map<String, Int>, String) () -> Unit"),
        ("context(@TypedMark<String, Int>(1 > 0) Map<String, Int>, String) () -> Unit", "context(@TypedMark Map<String, Int>, String) () -> Unit"),
    ])
    func contextualFunctionTypeKeepsGenericArgumentsInTheSameSegment(type: String, expected: String) throws {
        let (ast, ctx) = try buildASTModule(from: "typealias Handler = \(type)", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let alias = try #require(firstTypeAliasDecl(named: "Handler", in: ast, interner: ctx.interner))
        let ref = try #require(alias.underlyingType)
        #expect(renderTypeRef(ref, in: ast, interner: ctx.interner) == expected)
    }

    @Test(arguments: [
        "context(Map<String, Int) () -> Unit",
        "context(Map<,Int>) () -> Unit",
        "context(Map<String,, Int>) () -> Unit",
        "context(Map<String, Int>,, String) () -> Unit",
        "context(Map<String, Int>, String () -> Unit",
    ])
    func rejectsMalformedGenericContextFunctionType(type: String) throws {
        let (_, context) = try buildASTModule(from: "typealias Handler = \(type)", includeStdlib: false)
        #expect(context.diagnostics.hasError)
    }

    @Test
    func testBuildASTParsesContextFunctionTypeAlias() throws {
        let rendered = try renderedHandlerType(from: """
        package demo
        typealias Handler = context(A) (B) -> C
        """)
        #expect(rendered == "context(A) (B) -> C")
    }

    @Test
    func testBuildASTParsesSuspendContextFunctionTypeAlias() throws {
        let rendered = try renderedHandlerType(from: """
        package demo
        typealias Handler = context(A, B) suspend (C, D) -> E
        """)
        #expect(rendered == "context(A, B) suspend (C, D) -> E")
    }

    @Test
    func testBuildASTParsesSuspendBeforeContextFunctionTypeAlias() throws {
        let rendered = try renderedHandlerType(from: """
        package demo
        typealias Handler = suspend context(A, B) (C, D) -> E
        """)
        #expect(rendered == "context(A, B) suspend (C, D) -> E")
    }

    @Test
    func testSuspendContextFunctionTypeParameterParses() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface R
        fun <A> f(block: suspend context(R) () -> A): A = TODO()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testBuildASTParsesContextReceiverFunctionTypeAlias() throws {
        let rendered = try renderedHandlerType(from: """
        package demo
        typealias Handler = context(A) (Receiver) -> R
        """)
        #expect(rendered == "context(A) (Receiver) -> R")
    }

    @Test
    func testBuildASTParsesNamedContextParametersOnFunctionsAndProperties() throws {
        let (ast, ctx) = try buildASTModule(from: """
        @OptIn(kotlin.ExperimentalContextParameters::class)
        context(prefix: String)
        fun render(value: String): String = prefix + value

        @OptIn(kotlin.ExperimentalContextParameters::class)
        context(prefix: String)
        var current: String
            get() = prefix
            set(value) {}
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "render", in: ast, interner: ctx.interner))
        let property = try #require(ast.arena.declarations().lazy.compactMap { declaration -> PropertyDecl? in
            guard case let .propertyDecl(property) = declaration else { return nil }
            return property
        }.first { ctx.interner.resolve($0.name) == "current" })

        #expect(function.contextReceivers.count == 1)
        let functionContext = try #require(function.contextReceivers.first)
        #expect(ctx.interner.resolve(functionContext.name ?? ctx.interner.intern("<missing>")) == "prefix")
        #expect(functionContext.isContextParameter)
        #expect(property.contextReceivers.count == 1)
        let propertyContext = try #require(property.contextReceivers.first)
        #expect(ctx.interner.resolve(propertyContext.name ?? ctx.interner.intern("<missing>")) == "prefix")
        #expect(propertyContext.isContextParameter)
    }

    @Test(arguments: ["noinline", "crossinline"])
    func testBuildASTParsesInlineContextParameterModifiers(_ modifier: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        context(\(modifier) ctx: () -> Unit) inline fun foo() { ctx() }
        """, includeStdlib: false)
        let parseErrors = ctx.diagnostics.diagnostics.filter { $0.code.hasPrefix("KSWIFTK-PARSE-") }
        #expect(parseErrors.isEmpty, "Unexpected parse diagnostics: \(parseErrors)")
        guard let function = firstFunDecl(named: "foo", in: ast, interner: ctx.interner) else {
            Issue.record("Expected function foo in the AST; diagnostics: \(parseErrors)")
            return
        }
        guard let contextParameter = function.contextReceivers.first else {
            Issue.record("Expected one context parameter on foo; diagnostics: \(parseErrors)")
            return
        }

        #expect(function.contextReceivers.count == 1)
        #expect(ctx.interner.resolve(contextParameter.name ?? ctx.interner.intern("<missing>")) == "ctx")
        #expect(contextParameter.isContextParameter)
        #expect(contextParameter.isCrossinline == (modifier == "crossinline"))
        #expect(contextParameter.isNoinline == (modifier == "noinline"))
        #expect(renderTypeRef(contextParameter.type, in: ast, interner: ctx.interner) == "() -> Unit")
    }

    @Test
    func testBuildASTParsesContextKeywordAsContextParameterName() throws {
        let (ast, ctx) = try buildASTModule(from: """
        context(context: Int)
        fun f() = context
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))
        let contextParameter = try #require(function.contextReceivers.first)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(function.contextReceivers.count == 1)
        #expect(ctx.interner.resolve(contextParameter.name ?? ctx.interner.intern("<missing>")) == "context")
        #expect(contextParameter.isContextParameter)
    }

    @Test
    func testUnnamedContextParameterElementsAreRejected() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface R
        context(R)
        fun single() {}
        context(R, R)
        fun multi() {}
        fun outer() {
            context(R)
            fun local() {}
        }
        """, includeStdlib: false)
        let unnamed = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0030" }
        #expect(unnamed.count == 4, "\(ctx.diagnostics.diagnostics)")

        let single = try #require(firstFunDecl(named: "single", in: ast, interner: ctx.interner))
        #expect(single.contextReceivers.count == 1)
        #expect(single.contextReceivers.first?.isContextParameter == false)
        let multi = try #require(firstFunDecl(named: "multi", in: ast, interner: ctx.interner))
        #expect(multi.contextReceivers.count == 2)
        #expect(multi.contextReceivers.allSatisfy { !$0.isContextParameter })
    }

    @Test
    func testNamedAndAnonymousContextParametersAreNotRejected() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface R
        context(_: R)
        fun anon() {}
        context(r: R)
        fun named() {}
        fun apply(block: context(R) () -> String): String = "x"
        """, includeStdlib: false)
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0030" },
            "\(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testContextAnnotationNameIsNotAContextClause() throws {
        let (ast, ctx) = try buildASTModule(from: """
        annotation class context(val x: Int)
        @context(String)
        fun f() {}
        """, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))
        #expect(function.contextReceivers.isEmpty)
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0030" },
            "\(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testBuildASTParsesNestedGenericContextFunctionTypeAlias() throws {
        let rendered = try renderedHandlerType(from: """
        package demo
        typealias Handler = context(A<B>) (C<D>) -> E
        """)
        #expect(rendered == "context(A<B>) (C<D>) -> E")
    }

    @Test
    func testContextFunctionTypeParameterIsNotADeclarationContextReceiver() throws {
        let source = """
        package demo
        fun applyInt(block: context(Int) () -> String): String = "applyInt"
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let funDecl = try #require(firstFunDecl(named: "applyInt", in: ast, interner: ctx.interner))

        #expect(funDecl.receiverType == nil)
        #expect(funDecl.valueParams.count == 1)
        let blockType = try #require(funDecl.valueParams.first?.type)
        #expect(renderTypeRef(blockType, in: ast, interner: ctx.interner) == "context(Int) () -> String")
    }

    @Test
    func testContextFunctionTypeParameterSupportsExtensionReceiver() throws {
        let source = """
        package demo
        @OptIn(kotlin.ExperimentalContextParameters::class)
        inline fun build(noinline block: context(C) E.() -> Unit) { block(C(), E()) }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let function = try #require(firstFunDecl(named: "build", in: ast, interner: ctx.interner))
        let blockType = try #require(function.valueParams.first?.type)

        #expect(renderTypeRef(blockType, in: ast, interner: ctx.interner) == "context(C) E.() -> Unit")
    }

    @Test
    func testContextFunctionTypeQualifiedReceiverPreservesOuterTypeArguments() throws {
        let source = """
        package demo
        fun build(block: context(C) Outer<Int>.Inner<String>.() -> Unit) {}
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "build", in: ast, interner: ctx.interner))
        let blockType = try #require(function.valueParams.first?.type)
        guard case let .functionType(_, receiver?, _, _, _, _) = ast.arena.typeRef(blockType),
              case let .qualifiedNamed(segments, _) = ast.arena.typeRef(receiver)
        else {
            Issue.record("Expected a qualified named receiver on the contextual function type")
            return
        }

        #expect(segments.map { ctx.interner.resolve($0.name) } == ["Outer", "Inner"])
        #expect(
            segments.map { $0.args.map { renderTypeArgRef($0, in: ast, interner: ctx.interner) } } == [["Int"], ["String"]]
        )
    }

    @Test
    func testSuspendFunctionTypeExtensionReceiver() throws {
        let source = """
        package demo
        internal fun <R> (suspend () -> R).fireAndForget() {
            this.hashCode()
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let function = try #require(firstFunDecl(named: "fireAndForget", in: ast, interner: ctx.interner))
        let receiver = try #require(function.receiverType)
        #expect(renderTypeRef(receiver, in: ast, interner: ctx.interner) == "suspend () -> R")
        #expect(function.valueParams.isEmpty)
    }

    @Test(arguments: [
        ("suspend @C () -> Unit", true),
        ("suspend @C (Int) -> Unit", true),
        ("suspend @C Int.() -> Unit", true),
        ("suspend @C Int?.() -> Unit", true),
        ("suspend @T(\"a\") () -> Unit", true),
        ("@C suspend @D () -> Unit", true),
        ("suspend () -> Unit", true),
        ("suspend Int.() -> Unit", true),
        ("@C suspend () -> Unit", true),
        ("context(Int) suspend () -> Unit", true),
        ("suspend @C Int", false),
        ("suspend @C() -> Unit", false),
        ("suspend @C(Int) -> Unit", false),
    ])
    func validatesJVMAnnotationsAfterSuspendFunctionTypeModifier(type: String, accepted: Bool) throws {
        let context = makeContextFromSource("typealias Handler = \(type)", emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func testSuspendFunctionTypeLocalAnnotations(inLambda: Bool) throws {
        let declarations = """
        val block: suspend () -> Int = { 42 }
        var transform: suspend (Int) -> Int = { it + 1 }
        val receiver: suspend String.() -> Int = { length }
        val nullable: (suspend () -> Int)? = null
        """
        let source = inLambda
            ? "fun main() = runBlocking { \(declarations) }"
            : "fun main() { \(declarations) }"
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let expected = [
            "block": "suspend () -> Int",
            "transform": "suspend (Int) -> Int",
            "receiver": "suspend String.() -> Int",
            "nullable": "suspend () -> Int?",
        ]
        var checked = Set<String>()
        for expr in ast.arena.exprs {
            guard case let .localDecl(nameID, _, annotation?, _, _, _, _) = expr else { continue }
            let name = ctx.interner.resolve(nameID)
            guard let expectedType = expected[name] else { continue }
            guard case let .functionType(_, _, _, _, isSuspend, nullable) = ast.arena.typeRef(annotation) else {
                Issue.record("Expected a function type for \(name), not a named 'suspend' type")
                continue
            }
            #expect(isSuspend)
            #expect(nullable == (name == "nullable"))
            #expect(renderTypeRef(annotation, in: ast, interner: ctx.interner) == expectedType)
            checked.insert(name)
        }
        #expect(checked == Set(expected.keys))
    }

    private func renderTypeRef(_ typeRefID: TypeRefID, in ast: ASTModule, interner: StringInterner) -> String {
        guard let typeRef = ast.arena.typeRef(typeRefID) else {
            return "<invalid>"
        }
        switch typeRef {
        case let .named(path, args, nullable):
            let base = path.map(interner.resolve).joined(separator: ".")
            let renderedArgs = if args.isEmpty {
                ""
            } else {
                "<" + args.map { renderTypeArgRef($0, in: ast, interner: interner) }.joined(separator: ", ") + ">"
            }
            return base + renderedArgs + (nullable ? "?" : "")
        case let .qualifiedNamed(segments, nullable):
            let base = segments.map { segment in
                let renderedArgs = if segment.args.isEmpty {
                    ""
                } else {
                    "<" + segment.args.map { renderTypeArgRef($0, in: ast, interner: interner) }.joined(separator: ", ") + ">"
                }
                return interner.resolve(segment.name) + renderedArgs
            }.joined(separator: ".")
            return base + (nullable ? "?" : "")
        case let .functionType(contextReceivers, receiver, params, returnType, isSuspend, nullable):
            let contextPrefix = if contextReceivers.isEmpty {
                ""
            } else {
                "context(" + contextReceivers.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ") + ") "
            }
            let suspendPrefix = isSuspend ? "suspend " : ""
            let receiverPrefix = receiver.map { renderTypeRef($0, in: ast, interner: interner) + "." } ?? ""
            let paramsPart = params.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ")
            let rendered = contextPrefix + suspendPrefix + receiverPrefix + "(\(paramsPart)) -> " + renderTypeRef(returnType, in: ast, interner: interner)
            return rendered + (nullable ? "?" : "")
        case let .intersection(parts):
            return parts.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: " & ")
        case let .annotated(base, annotations):
            let renderedBase = renderTypeRef(base, in: ast, interner: interner)
            if annotations.isEmpty {
                return renderedBase
            } else {
                let renderedAnnotations = annotations.map { "@" + $0.name }.joined(separator: " ")
                return renderedAnnotations + " " + renderedBase
            }
        }
    }

    private func renderTypeArgRef(_ typeArgRef: TypeArgRef, in ast: ASTModule, interner: StringInterner) -> String {
        switch typeArgRef {
        case let .invariant(typeRefID):
            renderTypeRef(typeRefID, in: ast, interner: interner)
        case let .out(typeRefID):
            "out " + renderTypeRef(typeRefID, in: ast, interner: interner)
        case let .in(typeRefID):
            "in " + renderTypeRef(typeRefID, in: ast, interner: interner)
        case .star:
            "*"
        }
    }
}
#endif
