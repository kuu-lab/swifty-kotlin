#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharStringPlusArgumentShapeTests {
    @Test(arguments: [false, true])
    func ordinaryAndBootstrapPlusRespectArgumentShape(authored: Bool) throws {
        let files = authored ? ["kotlin/text/CharStringPlus.kt"] : []
        let positive = try semaContext(from: """
        fun direct(c: Char, s: String): String = c.plus(s)
        fun named(c: Char, s: String): String = c.plus(other = s)
        fun safe(c: Char?, s: String): String? = c?.plus(s)
        fun safeNamed(c: Char?, s: String): String? = c?.plus(other = s)
        fun binary(c: Char, s: String): String = c + s
        fun nominal(c: Char, i: Int): Char = c.plus(other = i)
        fun lexical(c: Char, s: String): Int {
            operator fun Char.plus(lexical: String): Int = lexical.length
            return c.plus(lexical = s)
        }
        """, bundledStdlibFiles: files)
        let ast = try #require(positive.ast)
        let sema = try #require(positive.sema)
        var calls: [String: Int] = [:]
        var unbound = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch expr {
            case let .memberCall(_, n, _, _, _), let .safeMemberCall(_, n, _, _, _):
                name = n
            default:
                continue
            }
            guard positive.interner.resolve(name) == "plus",
                  let range = ast.arena.exprRange(id),
                  positive.sourceManager.origin(of: range.start.file) == .user else { continue }
            guard let chosen = sema.bindings.callBindings[id]?.chosenCallee,
                  let symbol = sema.symbols.symbol(chosen) else {
                unbound += 1
                continue
            }
            let fqName = symbol.fqName.map(positive.interner.resolve).joined(separator: ".")
            let key = fqName.hasPrefix("__localfun_") ? "lexical" : fqName
            calls[key, default: 0] += 1
        }
        #expect(calls["kotlin.Char.plus"] == 1)
        #expect(calls["lexical"] == 1)
        #expect(calls["kotlin.text.plus", default: 0] == (authored ? 4 : 0))
        #expect(unbound == (authored ? 0 : 4))

        _ = try semaContext(from: """
        fun bad(c: Char, s: String): String = c.plus(wrong = s)
        fun badSafe(c: Char?, s: String): String? = c?.plus(wrong = s)
        fun spread(c: Char, s: String): String = c.plus(*s)
        fun spreadSafe(c: Char?, s: String): String? = c?.plus(*s)
        """, expecting: [.error("KSWIFTK-SEMA-0002", count: 4)], bundledStdlibFiles: files)
    }

    @Test(arguments: [false, true])
    func explicitPlusChoosesApplicablePlainLexicalExtension(authored: Bool) throws {
        let files = authored ? ["kotlin/text/CharStringPlus.kt"] : []
        let ctx = try semaContext(from: """
        fun named(c: Char, s: String): Int {
            fun Char.plus(lexical: String): Int = lexical.length
            return c.plus(lexical = s)
        }
        fun namedSafe(c: Char?, s: String): Int? {
            fun Char.plus(lexical: String): Int = lexical.length
            return c?.plus(lexical = s)
        }
        fun direct(c: Char, s: String): Int {
            fun Char.plus(other: String): Int = other.length
            return c.plus(s)
        }
        fun safe(c: Char?, s: String): Int? {
            fun Char.plus(other: String): Int = other.length
            return c?.plus(other = s)
        }
        fun same(c: Char, s: String): String {
            fun Char.plus(other: String): String = "lexical"
            return c.plus(s)
        }
        fun sameSafe(c: Char?, s: String): String? {
            fun Char.plus(other: String): String = "lexical"
            return c?.plus(s)
        }
        fun generic(c: Char, s: String): String {
            fun <T> Char.plus(other: T): T = other
            return c.plus<String>(s)
        }
        fun genericSafe(c: Char?, s: String): String? {
            fun <T> Char.plus(other: T): T = other
            return c?.plus<String>(other = s)
        }
        fun binary(c: Char, s: String): String {
            fun Char.plus(other: String): Int = other.length
            return c + s
        }
        """, bundledStdlibFiles: files)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var selected = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch expr {
            case let .memberCall(_, n, _, _, _), let .safeMemberCall(_, n, _, _, _):
                name = n
            default:
                continue
            }
            guard ctx.interner.resolve(name) == "plus",
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let binding = try #require(sema.bindings.callBindings[id])
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.localFunction))
            selected += 1
        }
        #expect(selected == 8)

        _ = try semaContext(from: """
        fun bad(c: Char, s: String): String = c.plus<Int>(s)
        fun badSafe(c: Char?, s: String): String? = c?.plus<Int>(s)
        """, expecting: [.error("KSWIFTK-SEMA-0002", count: 2)], bundledStdlibFiles: files)
    }
}
#endif
