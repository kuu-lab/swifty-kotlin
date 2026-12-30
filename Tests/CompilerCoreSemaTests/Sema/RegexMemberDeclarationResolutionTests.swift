@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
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

@Suite
struct RegexTransformExtensionTierTests {
    @Test func emptyMemberTierUsesScopedTransformExtensions() throws {
        let ctx = makeContextFromSources([
            """
            package probe
            import kotlin.text.Regex
            import kotlin.text.MatchResult

            fun CharSequence.replace(regex: Regex, replacement: (MatchResult) -> String): Int = 42
            fun lexical(text: CharSequence, regex: Regex): Int =
                text.replace(regex) { it.value }
            fun lexicalValue(match: MatchResult): String = match.value
            fun lexicalReference(text: CharSequence, regex: Regex): Int =
                text.replace(regex, ::lexicalValue)
            """,
            """
            package unimported
            import kotlin.text.Regex
            import kotlin.text.MatchResult
            fun CharSequence.replace(regex: Regex, replacement: (MatchResult) -> CharSequence): Int = 7
            """,
            """
            package ordinary
            import kotlin.text.Regex
            import kotlin.text.MatchResult
            fun standard(text: CharSequence, regex: Regex): String =
                text.replace(regex = regex, replacement = { it.value })
            fun safe(text: CharSequence?, regex: Regex): String? =
                text?.replace(regex) { it.value }
            fun standardValue(match: MatchResult): String = match.value
            fun standardReference(text: CharSequence, regex: Regex): String =
                text.replace(regex, ::standardValue)
            fun invalid(badValues: CharSequence, regex: Regex) =
                badValues.replace(regex, wrong = { match: MatchResult -> match.value })
            """,
        ], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/text/RegexTransform.kt", contents: Data("""
            package kotlin.text
            class Regex
            interface MatchResult { val value: String }
            fun CharSequence.replace(regex: Regex, replacement: (MatchResult) -> CharSequence): String = "source"
            """.utf8), origin: .bundledStdlib)
        try? runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: ctx.sourceManager,
            solver: ConstraintSolver(), resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
            interner: ctx.interner, diagnostics: ctx.diagnostics
        )
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let receiver: ExprID
            let callee: InternedString
            let range: SourceRange
            let safe: Bool
            switch expression {
            case let .memberCall(value, name, _, _, site):
                (receiver, callee, range, safe) = (value, name, site, false)
            case let .safeMemberCall(value, name, _, _, site):
                (receiver, callee, range, safe) = (value, name, site, true)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(callee) == "replace",
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            let receiverType = try #require(sema.bindings.exprType(for: receiver))
            #expect(driver.helpers.collectMemberFunctionCandidates(
                named: callee, receiverType: sema.types.makeNonNullable(receiverType),
                sema: sema, interner: ctx.interner
            ).isEmpty)
            if ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                continue
            }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let target = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            targets.append(target)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0, 1: 1])
            if target == "probe.replace" {
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            } else {
                #expect(sema.bindings.exprType(for: id) == (safe
                    ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
            }
        }
        #expect(targets.sorted() == [
            "kotlin.text.replace", "kotlin.text.replace", "kotlin.text.replace",
            "probe.replace", "probe.replace",
        ])
        #expect(invalidRanges.count == 1)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }
}
