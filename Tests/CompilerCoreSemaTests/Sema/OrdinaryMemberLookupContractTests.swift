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
