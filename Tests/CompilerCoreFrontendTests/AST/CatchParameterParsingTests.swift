#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CatchParameterParsingTests {
    @Test(arguments: [
        "try { } catch { }",
        "try { } catch () { }",
        "try { } catch (e) { }",
        "try { } catch (e, f) { }",
        "try { } catch (e: Exception, f: Exception) { }",
        "try { } catch (e: Exception { }",
        "try { } catch finally { }",
    ])
    func rejectsMalformedCatchParameter(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()

        #expect(lexed.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-PARSE-0028"
        })
    }

    @Test(arguments: [
        "try { } catch (e: Exception) { }",
        "try { } catch (e: Exception) { } finally { }",
        "try { } catch (e: Exception) { } catch (f: Throwable) { }",
        "try { } catch (@Suppress(\"x\") e: Exception) { }",
        "try { } catch (e: Map<K, V>) { }",
    ])
    func acceptsWellFormedCatchParameter(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct CatchParameterLongTryTests {
    @Test
    func catchParameterIsParsedBeforeALongCatchBody() throws {
        let body = String(repeating: "a = a + 1\n", count: 1_000)
        let lexed = lex("try { } catch (e: Exception) {\n\(body)}")
        try #require(lexed.tokens.count > 4_096)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        let clauses = arena.exprs.flatMap { expr -> [CatchClause] in
            guard case let .tryExpr(_, catchClauses, _, _) = expr else { return [] }
            return catchClauses
        }
        #expect(clauses.map { $0.paramName.map { lexed.interner.resolve($0) } } == ["e"])
        #expect(clauses.first?.paramType != nil)
    }
}
#endif
