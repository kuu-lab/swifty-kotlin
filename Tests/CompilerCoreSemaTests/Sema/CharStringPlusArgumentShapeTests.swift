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
}
#endif
