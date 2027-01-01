@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ForwardReferenceMemberLookupTests {
    @Test(arguments: [false, true])
    func precheckPublishesMemberOverloadAndInvokeTypesAcrossFiles(useFirst: Bool) throws {
        let declaring = """
        class Callable { operator fun invoke(): Boolean = true }
        class Box {
            val withArg = choose(1)
            val noArg = choose()
            val callable: Callable = Callable()
            val invoked = callable()
            fun choose(value: Int): String = "argument"
            fun choose(): Int = 7
        }
        """
        let using = """
        fun read(box: Box) {
            val text: String = box.withArg
            val number: Int = box.noArg
            val flag: Boolean = box.invoked
        }
        """
        let sources = useFirst ? [using, declaring] : [declaring, using]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, type) in [("Box.withArg", sema.types.stringType), ("Box.noArg", sema.types.intType),
                             ("Box.invoked", sema.types.booleanType)] {
            let property = try #require(ctx.symbol(name))
            #expect(sema.symbols.propertyType(for: property) == type)
        }
        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .call(callee, _, args, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "choose" else { continue }
            count += 1
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["Box", "choose"])
            #expect(signature.parameterTypes == (args.isEmpty ? [] : [sema.types.intType]))
            #expect(signature.returnType == (args.isEmpty ? sema.types.intType : sema.types.stringType))
        }
        #expect(count == 2)
    }
}

@Suite struct LiteralAwareMemberFallbackTests {
    @Test(arguments: ["Byte", "UByte"])
    func namedNarrowLiteralBindsTheDeclaredMember(type: String) throws {
        let literal = type == "Byte" ? "-128" : "255u"
        let ctx = try semaContext(from: """
        class Buf { fun write(value: \(type)) {} }
        fun f(buf: Buf) { buf.write(value = \(literal)) }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "write"
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["Buf", "write"])
        #expect(signature.parameterTypes == [type == "Byte" ? sema.types.byteType : sema.types.ubyteType])
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test(arguments: ["Byte", "UByte"])
    func definitelyNullReceiverRetainsUnsafeDiagnosticForNarrowLiteral(type: String) throws {
        let literal = type == "Byte" ? "-128" : "255u"
        let ctx = makeContextFromSource("""
        class Buf { fun write(value: \(type)) {} }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.write(value = \(literal))
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0026" })
        #expect(diagnostic.message == "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.")
        #expect(!ctx.diagnostics.diagnostics.contains {
            ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0024"].contains($0.code)
        })
    }
}

@Suite struct ShapedExtensionCandidateLookupTests {
    @Test func namedAndInfixCallsRetainTheirOwnSelectedOverloads() throws {
        let ctx = try semaContext(from: """
        class Box
        infix fun Box.pick(value: Int): Int = value
        fun Box.pick(value: String): String = value
        fun select(box: Box) {
            val named: String = box.pick(value = "named")
            val infixResult: Int = box pick 7
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "pick"
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let isInfix = ast.arena.isInfixCall(call)
            #expect(selected.fqName.map(ctx.interner.resolve) == ["pick"])
            #expect(selected.flags.contains(.infixFunction) == isInfix)
            #expect(signature.parameterTypes == [isInfix ? sema.types.intType : sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ImplicitReceiverMemberLookupContractTests {
    @Test(arguments: ["Boolean", "String"])
    func nearerOrdinaryMemberWinsOnlyWhenApplicable(innerParameter: String) throws {
        let ctx = try semaContext(from: """
        class Outer { fun pick(value: Boolean): Int = 1 }
        class Inner { fun pick(value: \(innerParameter)): Int = 2 }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun select(outer: Outer, inner: Inner): Int =
            scopeOf(outer) { scopeOf(inner) { pick(true) } }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let expectedOwner = innerParameter == "Boolean" ? "Inner" : "Outer"
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == [expectedOwner, "pick"])
    }
}
#endif

@Suite
struct NoStdlibMemberResolutionContractTests {
    @Test(arguments: [
        "fun probe(values: List<Int>) = values.reversed()",
        "fun probe(values: Iterable<Int>) = values.asIterable()",
        "fun probe(values: Sequence<Int>) = values.toMutableSet()",
        "fun probe(values: List<Int>) = values.toIntArray()",
        "fun probe(values: List<Int>) = values.getOrNull(0)",
        "fun probe(values: MutableList<Int>) { values.sort() }",
        "fun probe(values: Sequence<Int>) = values.map { it }",
        "package kotlin.collections\ninterface Map<K, out V>\nfun probe(values: Map<Int, String>) = values.contains(1)",
        "fun probe(values: Array<Int>) = values.copyOf()",
        "fun probe(text: String) = text.chunked(2)",
        "fun probe(ch: Char) = ch.digitToInt()",
        "fun probe() = (2..2).random()",
    ])
    func migratedStdlibExtensionsRequireDeclarationsWithoutStdlib(snippet: String) throws {
        try NativeStdlibOwnershipMode.expectUnresolvedWithoutStdlib(source: snippet)
    }

    @Test(arguments: [
        """
        fun probe(values: List<String>): String {
            fun List<String>.reversed(): String = "local"
            return values.reversed()
        }
        """,
        """
        private fun Sequence<Int>.toMutableSet(): String = "local"
        fun probe(values: Sequence<Int>?): String? = values?.toMutableSet()
        """,
        """
        fun probe(values: Array<String>): String {
            fun Array<String>.asIterable(): String = "local"
            return values.asIterable()
        }
        """,
        """
        package kotlin.collections
        interface Map<K, out V>
        fun probe(values: Map<String, Int>): String {
            fun Map<String, Int>.contains(key: String): String = "local"
            return values.contains("k")
        }
        """,
        """
        fun String.chunked(value: Boolean): Int = if (value) 1 else 0
        fun probe(text: String): Int = text.chunked(true)
        """,
    ])
    func lexicalSameNamedExtensionResolvesWithoutStdlib(snippet: String) throws {
        _ = try semaContext(from: snippet, includeStdlib: false)
    }
}

@Suite
struct QualifiedEntryLookupContractTests {
    @Test
    func packageClassifierAndShadowedValuePathsKeepTheirBindings() throws {
        let ctx = try semaContext(from: [
            """
            package library
            class Holder {
                object Nested { fun run(): Int = 1 }
                class Constructed(val n: Int)
            }
            fun choose(x: Int): Int = x
            """,
            """
            package consumer
            fun ordinary(): Int = library.choose(1)
            fun nested(): Int = library.Holder.Nested.run()
            fun make(): library.Holder.Constructed = library.Holder.Constructed(2)
            """,
            """
            package shadow
            class Item { fun run(): Int = 2 }
            class Container { val Nested = Item() }
            object library { val Holder = Container() }
            fun ordinary(): Int = library.Holder.Nested.run()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedNested = try #require(ctx.symbol("library.Holder.Nested"))
        let expectedConstructorOwner = try #require(sema.symbols.lookupNominal(
            fqName: ["library", "Holder", "Constructed"].map(ctx.interner.intern)
        ))
        let expectedRuns = Set([
            try #require(ctx.symbol("library.Holder.Nested.run")),
            try #require(ctx.symbol("shadow.Item.run")),
        ])
        let expectedChoose = try #require(ctx.symbol("library.choose"))

        var actualRuns: Set<SymbolID> = []
        var qualifiedNested = 0
        var constructors = 0
        var packageCalls = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expr else { continue }
            let id = ExprID(rawValue: Int32(index))
            switch ctx.interner.resolve(name) {
            case "Nested":
                if sema.bindings.isFQNQualifiedValueExpr(id) {
                    #expect(sema.bindings.identifierSymbol(for: id) == expectedNested)
                    qualifiedNested += 1
                }
            case "run":
                actualRuns.insert(try #require(sema.bindings.callBinding(for: id)?.chosenCallee))
            case "Constructed":
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.symbol(chosen)?.kind == .constructor)
                #expect(sema.symbols.parentSymbol(for: chosen) == expectedConstructorOwner)
                constructors += 1
            case "choose":
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == expectedChoose)
                packageCalls += 1
            default:
                break
            }
        }
        #expect(actualRuns == expectedRuns)
        #expect(qualifiedNested == 1)
        #expect(constructors == 1)
        #expect(packageCalls == 1)
    }

    @Test(arguments: ["choose", "topLevelProp"])
    func valueInScopeHidesEveryMemberOfTheSameNamedPackage(member: String) throws {
        _ = try semaContext(from: [
            """
            package library
            fun choose(x: Int): Int = x
            val topLevelProp: Int = 1
            """,
            """
            package shadow
            object library
            fun use(): Int = library.\(member)\(member == "choose" ? "(1)" : "")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: member)], includeStdlib: false)
    }

    @Test
    func extensionPropertyDoesNotHideTheSameNamedPackage() throws {
        let ctx = try semaContext(from: [
            """
            package library
            fun choose(x: Int): Int = x
            """,
            """
            package consumer
            val Int.library: Int get() = 0
            fun use(): Int = library.choose(1)
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
