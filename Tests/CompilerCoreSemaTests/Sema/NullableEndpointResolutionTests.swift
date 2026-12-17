@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct NullableEndpointResolutionTests {
    @Test(arguments: [false, true])
    func userExtensionsWinOverDefaultImports(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
            class Payload(val accepted: Boolean)
            fun List<Payload>.firstOrNull(): String = "custom-first"
            fun <T> Collection<T>.lastOrNull(select: (Int) -> Boolean): String = "custom-last"
            fun chooseFirst(values: List<Payload>): String = values.firstOrNull()
            fun chooseLast(values: Collection<Payload>): String = values.lastOrNull { it > 0 }
            """, includeStdlib: includeStdlib)
    }

    @Test
    func bundledEndpointsPreserveNullabilityAndPredicateTypes() throws {
        let ctx = try semaContext(from: """
            class Payload(val accepted: Boolean)
            fun onIterable(items: Iterable<Payload>): Payload? = items.firstOrNull()
            fun onCollection(items: Collection<Payload>): Payload? = items.lastOrNull()
            fun firstList(items: List<Payload>): Payload? = items.firstOrNull { it.accepted }
            fun lastList(items: List<Payload>): Payload? = items.lastOrNull { it.accepted }
            fun firstCollection(items: Collection<Payload>): Payload? = items.firstOrNull { it.accepted }
            fun lastIterable(items: Iterable<Payload>): Payload? = items.lastOrNull { it.accepted }
            fun lastSafe(items: List<Payload>?): Payload? = items?.lastOrNull { it.accepted }
            fun firstSequence(items: Sequence<Int>): Int? = items.firstOrNull { it > 0 }
            fun lastRange(items: IntRange): Int? = items.lastOrNull()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let files = Set(ctx.options.inputs)
        var checkedCalls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let (name, range): (InternedString, SourceRange)
            switch expression {
            case let .memberCall(_, callee, _, _, site), let .safeMemberCall(_, callee, _, _, site):
                (name, range) = (callee, site)
            default:
                continue
            }
            guard files.contains(ctx.sourceManager.path(of: range.start.file)),
                  ["firstOrNull", "lastOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            checkedCalls += 1
        }
        #expect(checkedCalls == 9)
    }

    @Test
    func argumentsMustMatchAnExistingEndpointOverload() throws {
        _ = try semaContext(from: """
            fun incorrect(items: List<Int>) = items.firstOrNull(1, 2)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
