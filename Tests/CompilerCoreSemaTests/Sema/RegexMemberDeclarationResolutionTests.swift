@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RegexPatternPropertyTests {
    @Test func patternResolvesAsAPropertyThroughSafeCalls() throws {
        let ctx = try semaContext(from: """
        fun text(regex: Regex): String = regex.pattern
        fun safeText(regex: Regex?): String? = regex?.pattern
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func patternCannotBeCalledAsAFunction() throws {
        _ = try semaContext(from: """
        fun invalid(regex: Regex) { regex.pattern() }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "pattern")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

@Suite
struct RegexSearchOverloadTests {
    @Test func searchUsesNormalOverloadResolution() throws {
        let ctx = try semaContext(from: """
        fun first(regex: Regex?, input: CharSequence): MatchResult? =
            regex?.find(input = input)

        fun all(regex: Regex?, input: CharSequence): Sequence<MatchResult>? =
            regex?.findAll(input = input)

        fun tail(regex: Regex, input: CharSequence): Sequence<MatchResult> =
            regex.findAll(input = input, startIndex = 2)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var resolved = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, callRange), let .safeMemberCall(_, name, _, _, callRange):
                (callee, range) = (name, callRange)
            default:
                continue
            }
            guard !ctx.sourceManager.path(of: range.start.file).contains("__bundled_"),
                  ["find", "findAll"].contains(ctx.interner.resolve(callee))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve).prefix(3) == ["kotlin", "text", "Regex"])
            resolved += 1
        }
        #expect(resolved == 3)
    }

    @Test func searchReportsArgumentTypeAndLabelFailures() throws {
        _ = try semaContext(from: """
        fun invalid(regex: Regex) {
            regex.find(input = 1)
            regex.findAll(notInput = "abc")
        }
        """, expecting: [.error("KSWIFTK-SEMA-0473"), .error("KSWIFTK-SEMA-0002")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

@Suite
struct MatchResultPropertyResolutionTests {
    @Test func propertiesAndNextKeepTheirNullableResultTypes() throws {
        let ctx = try semaContext(from: """
        fun value(match: MatchResult?): String? = match?.value
        fun groups(match: MatchResult?): List<String>? = match?.groupValues
        fun next(match: MatchResult?): MatchResult? = match?.next()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func propertiesCannotBeCalledAsFunctions() throws {
        _ = try semaContext(from: """
        fun invalid(match: MatchResult) {
            match.value()
            match.groupValues()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "value"),
            .error("KSWIFTK-SEMA-0024", containing: "groupValues"),
        ], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
