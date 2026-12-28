@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableListDeclarationIdentityTests {
    @Test func userExtensionsRetainTheirPredicateTypeDespiteReceiverSpelling() throws {
        let ctx = try semaContext(from: """
        package shadows
        class MutableList<T>
        fun <T> MutableList<T>.removeAll(predicate: (String) -> Boolean): String =
            if (predicate("value")) "own" else "bad"
        fun <T> MutableList<T>.retainAll(predicate: (String) -> Boolean): String =
            if (predicate("value")) "own" else "bad"
        fun a(x: MutableList<Int>): String = x.removeAll { it.length > 0 }
        fun b(x: MutableList<Int>): String = x.retainAll { it.length > 0 }
        fun canonicalRemove(x: kotlin.collections.MutableList<Int>): Boolean =
            x.removeAll { it > 1 }
        fun canonicalRetain(x: kotlin.collections.ArrayList<Int>): Boolean =
            x.retainAll { it > 1 }
        fun safeRemove(x: kotlin.collections.MutableList<Int>?): Boolean? =
            x?.removeAll { it > 1 }
        fun safeRetain(x: kotlin.collections.ArrayList<Int>?): Boolean? =
            x?.retainAll { it > 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: Set<String> = []
        var matchingCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["removeAll", "retainAll"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.insert(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            matchingCalls += 1
        }
        #expect(matchingCalls == 6)
        #expect(owners == ["shadows.removeAll", "shadows.retainAll",
                           "kotlin.collections.removeAll", "kotlin.collections.retainAll"])
    }

    @Test func mutableListClassifierUsesDeclarationIdentity() throws {
        let fixture = makeTypeCheckFixture()
        let classifier = ReceiverClassifier(sema: fixture.sema, interner: fixture.interner)
        for (path, expected) in [
            (["kotlin", "collections", "MutableList"], true),
            (["kotlin", "collections", "ArrayList"], true),
            (["shadows", "MutableList"], false),
            (["MutableList"], false),
            (["kotlin", "collections", "nested", "MutableList"], false),
        ] {
            let names = path.map { fixture.interner.intern($0) }
            let symbol = fixture.symbols.define(
                kind: .class, name: try #require(names.last), fqName: names,
                declSite: nil, visibility: .public
            )
            let type = fixture.types.make(.classType(ClassType(
                classSymbol: symbol, args: [.invariant(fixture.types.intType)],
                nullability: .nonNull
            )))
            #expect(classifier.isMutableListCollectionType(type) == expected)
        }
    }
}
