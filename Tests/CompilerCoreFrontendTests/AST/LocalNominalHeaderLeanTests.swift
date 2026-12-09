@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalNominalHeaderLeanTests {
    @Test(arguments: [
        "", "@", "@field:", "@ @A class C", "@A. class C", "@A< class C",
        "@A( class C", "@A class C", "@field:pkg.A<T>(listOf(1, 2)) @B open class C",
        #"@A<T("${if (left > right) 1 else 2}")> class C"#,
        "@A<B<(Int) -> Unit>> protected interface C", "@class.object public typealias T = Int",
        "@`field`:A class C", "@`unknown`:A class C", "private class `when`",
        "class", "object {}", "object : Parent {}", "object Name {}", "typealias out = Int",
        "enum class E { A }", "enum class {}", "enum object X", "enum", "enum@ while (false) {}",
        "outer@ for (x in items) {}", "companion@ while (false) {}", "open@ while (false) {}",
        "context@ while (false) {}", "fun interface I", "companion object J",
        "companion @A internal interface I", "companion enum class E",
        "companion companion interface I", "companion @A(",
    ])
    func headerMatchesSwiftAtEveryStart(source: String) {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        for start in 0 ... tokens.count {
            #expect(
                LeanParser.scanLocalNominalHeader(tokens, from: start, interner: lexed.interner)
                    == legacyHeader(tokens, from: start, interner: lexed.interner),
                "Start index \(start) in \(source)"
            )
        }
    }

    @Test
    func functionAndLambdaBuildLocalNominalsAndKeepExpressionFallbacks() throws {
        let (ast, context) = try buildASTModule(from: """
        annotation class Marker(val value: Int)

        fun f() {
            @Marker((1 + 2))
            open class Local
            companion@ while (false) {}
            val value = object {}
            val lambda = {
                class InLambda
                val nested = object {}
                1
            }
        }
        """, includeStdlib: false)

        let localClasses = ast.arena.exprs.compactMap { expression -> ClassDecl? in
            guard case let .localNominalDecl(declID, _) = expression,
                  case let .classDecl(declaration)? = ast.arena.decl(declID)
            else { return nil }
            return declaration
        }
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(Set(localClasses.map { context.interner.resolve($0.name) }) == ["Local", "InLambda"])
        let local = try #require(localClasses.first { context.interner.resolve($0.name) == "Local" })
        #expect(local.annotations.map(\.name) == ["Marker"])
        #expect(ast.arena.exprs.contains {
            guard case let .whileExpr(_, _, label?, _) = $0 else { return false }
            return context.interner.resolve(label) == "companion"
        })
        #expect(ast.arena.exprs.filter {
            if case .objectLiteral = $0 { return true }
            return false
        }.count == 2)
    }

    @Test(arguments: [
        ("interface Local", "KSWIFTK-SEMA-0429"),
        ("fun interface Local", "KSWIFTK-SEMA-0429"),
        ("companion object Local", "KSWIFTK-SEMA-0401"),
    ])
    func localInterfaceAndCompanionObjectKeepTheirDiagnostics(statement: String, code: String) throws {
        let (_, context) = try buildASTModule(from: "fun f() { \(statement) {} }", includeStdlib: false)
        #expect(context.errorDiagnostics.map(\.code) == [code])
    }

    private func legacyHeader(
        _ tokens: [Token], from start: Int, interner: StringInterner
    ) -> LeanParser.LocalNominalHeader? {
        var index = start
        while index < tokens.count {
            let kind = tokens[index].kind
            let next = index + 1 < tokens.count ? tokens[index + 1].kind : nil
            if kind == .symbol(.at) {
                guard let parsed = AnnotationParsingSupport.parseAnnotation(
                    from: tokens, start: index, interner: interner, allowUseSiteTarget: true
                ) else { return nil }
                index = parsed.nextIndex
                continue
            }
            if case let .keyword(keyword) = kind,
               KotlinParser.isDeclarationModifierKeyword(keyword)
                || (keyword == .enum && next != nil && next != .keyword(.class))
            {
                index += 1
                continue
            }
            if kind.isLabelName, next == .symbol(.at) { return nil }
            let nameIndex: Int? = switch kind {
            case .keyword(.class), .keyword(.object), .keyword(.typealias): index + 1
            case .keyword(.enum) where next == .keyword(.class): index + 2
            default: nil
            }
            let hasName = nameIndex.map {
                $0 < tokens.count && TypeRefParserCore.isDeclarationNameToken(tokens[$0].kind)
            } ?? false
            return .init(index: index, hasName: hasName)
        }
        return nil
    }
}
