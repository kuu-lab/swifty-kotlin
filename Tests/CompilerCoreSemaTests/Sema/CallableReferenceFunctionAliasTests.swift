#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReferenceFunctionAliasTests {
    @Test func unqualifiedFunctionAliasUsesOrdinaryExtensionPropertyApplicability() throws {
        let ctx = try semaContext(from: """
        typealias Receiver = kotlin.Int.() -> String
        typealias Int = Receiver
        typealias Nominal = Box
        class Box(val item: String)
        val Receiver.baz: String get() = "a"
        fun Receiver.pick(): String = "b"
        fun property(): (Receiver) -> String = Receiver::baz
        fun function(): (Receiver) -> String = Receiver::pick
        fun namesake(): (Receiver) -> String = Int::baz
        fun nominal(): (Nominal) -> String = Nominal::item
        fun shadow(Receiver: Receiver): () -> String = Receiver::baz
        """, includeStdlib: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return id
        }
        try #require(references.count == 5)
        for reference in references {
            guard case let .callableRef(_, member, _) = ast.arena.expr(reference),
                  case let .symbol(target)? = sema.bindings.callableTargets[reference],
                  let targetSymbol = sema.symbols.symbol(target)
            else {
                Issue.record("Expected ordinary declared callable reference target.")
                continue
            }
            #expect(targetSymbol.name == member)
            let memberName = ctx.interner.resolve(member)
            #expect(sema.bindings.callableRefKind(for: reference) == (memberName == "pick" ? .functionRef : .propertyRef))
        }
        let unbound = references.filter { sema.bindings.isUnboundCallableRef($0) }
        #expect(unbound.count == 4)
        let bound = try #require(references.first { !sema.bindings.isUnboundCallableRef($0) })
        #expect(sema.bindings.callableRefKind(for: bound) == .propertyRef)
    }

    @Test func functionAliasDoesNotResolveMissingOrInapplicableProperty() throws {
        let ctx = try semaContext(from: """
        typealias Receiver = Int.() -> String
        val String.wrong: String get() = "bad"
        fun missing() = Receiver::absent
        fun inapplicable() = Receiver::wrong
        """, expecting: [.error("KSWIFTK-SEMA-0022", count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0022" })
    }
}
#endif
