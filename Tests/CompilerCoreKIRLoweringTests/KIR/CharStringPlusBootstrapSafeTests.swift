#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharStringPlusBootstrapSafeTests {
    @Test
    func safeBootstrapConcatOnlyEvaluatesArgumentAfterNullGuard() throws {
        let ctx = try kirContext(from: """
        fun suffix(): String = "!"
        fun direct(c: Char): String = c.plus(suffix())
        fun safe(c: Char?): String? = c?.plus(other = suffix())
        fun lexical(c: Char?, s: String): Int? {
            operator fun Char.plus(lexical: String): Int = lexical.length
            return c?.plus(lexical = s)
        }
        """)
        let kir = try #require(ctx.kir)
        let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl else { return nil }
            return function
        }
        for name in ["direct", "safe"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let body = function.body
            let suffix = try #require(body.firstIndex {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "suffix"
            })
            let concat = try #require(body.firstIndex {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "__kk_string_concat_flat" && args.count == 2
            })
            #expect(suffix < concat)
            #expect(!body.contains {
                guard case let .call(nil, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "plus"
            })
            if name == "safe" {
                let guardIndex = try #require(body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                #expect(guardIndex < suffix)
            }
        }
        let lexical = try #require(functions.first { ctx.interner.resolve($0.name) == "lexical" })
        #expect(lexical.body.contains {
            guard case let .call(symbol?, callee, args, _, _, _, _, _) = $0 else { return false }
            return symbol != .invalid && ctx.interner.resolve(callee) == "plus" && args.count == 2
        })
    }
}
#endif
