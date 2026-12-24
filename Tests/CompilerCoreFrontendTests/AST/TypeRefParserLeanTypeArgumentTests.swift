#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite("TypeRefParser Lean type arguments")
struct TypeRefParserLeanTypeArgumentTests {
    private struct Fixture {
        let result: TypeRefParserCore.TypeRefParseResult?
        let tokens: [Token]
        let arena: ASTArena
        let interner: StringInterner
        let diagnostics: DiagnosticEngine
    }

    @Test
    func generatedTypeArgumentActionsPreserveParserTransitions() throws {
        let name = StringInterner().intern("T")
        let cases: [(LeanParser.TypeRefArgumentPhase, TokenKind, LeanParser.TypeRefArgumentAction)] = [
            (.opening, .symbol(.lessThan), .opened),
            (.opening, .eof, .reject),
            (.firstArgument, .symbol(.greaterThan), .reject),
            (.firstArgument, .symbol(.star), .star),
            (.firstArgument, .keyword(.in), .inProjection),
            (.afterComma, .softKeyword(.out), .outProjection),
            (.afterComma, .identifier(name), .invariant),
            (.afterComma, .symbol(.greaterThan), .close),
            (.afterArgument, .symbol(.comma), .comma),
            (.afterArgument, .identifier(name), .reject),
        ]
        for (phase, token, expected) in cases {
            let action = try #require(LeanParser.typeRefArgumentAction(
                for: token, phase: phase, diagnostics: nil, range: nil
            ))
            #expect(action == expected)
        }
        let scalar = try #require(TypeRefArgumentPlanScalar(resolve: LeanParser.resolveFeatureSymbol))
        for phase: UInt8 in [4, 127, 255] {
            let rejected = scalar.call(.init(phase: phase, kind: 0))
            #expect(rejected?.action == .reject)
        }
        #expect(TypeRefArgumentPlanScalar(resolve: { _ in nil }) == nil)
    }

    @Test
    func nestedProjectedArgumentsKeepTheirASTAndTrailingComma() throws {
        let fixture = parse("List<out Map<in K, V>, *, in T,>")
        let parsed = try #require(fixture.result)
        #expect(parsed.consumed == fixture.tokens.count)
        #expect(fixture.diagnostics.diagnostics.isEmpty)

        guard case let .named(path, args, nullable) = fixture.arena.typeRef(parsed.ref) else {
            Issue.record("Expected a named List type")
            return
        }
        #expect(path == [fixture.interner.intern("List")])
        #expect(!nullable)
        #expect(args.count == 3)

        guard case let .out(mapRef) = args[0],
              case let .named(mapPath, mapArgs, mapNullable) = fixture.arena.typeRef(mapRef)
        else {
            Issue.record("Expected the first argument to be out Map<in K, V>")
            return
        }
        #expect(mapPath == [fixture.interner.intern("Map")])
        #expect(!mapNullable)
        #expect(mapArgs.count == 2)
        guard case let .in(keyRef) = mapArgs[0],
              case let .named(keyPath, _, _) = fixture.arena.typeRef(keyRef)
        else {
            Issue.record("Expected Map's first argument to be in K")
            return
        }
        #expect(keyPath == [fixture.interner.intern("K")])

        #expect(args[1] == .star)
        guard case let .in(valueRef) = args[2],
              case let .named(valuePath, _, _) = fixture.arena.typeRef(valueRef)
        else {
            Issue.record("Expected List's third argument to be in T")
            return
        }
        #expect(valuePath == [fixture.interner.intern("T")])
    }

    @Test
    func malformedOrUnclosedListsStopBeforeTheOpeningAngle() throws {
        for source in [
            "List<>",
            "List<, T>",
            "List<T,, U>",
            "List<out>",
            "List<in>",
            "List<T",
            "List<Outer<Inner>",
        ] {
            let fixture = parse(source)
            let parsed = try #require(fixture.result, Comment(rawValue: source.debugDescription))
            #expect(parsed.consumed == 1, Comment(rawValue: source.debugDescription))
            #expect(fixture.tokens[parsed.consumed].kind == .symbol(.lessThan))
            #expect(fixture.diagnostics.diagnostics.isEmpty)
            guard case let .named(path, args, _) = fixture.arena.typeRef(parsed.ref) else {
                Issue.record("Expected the unparameterized List prefix for \(source)")
                continue
            }
            #expect(path == [fixture.interner.intern("List")])
            #expect(args.isEmpty)
        }
    }

    @Test
    func nestedCloseLeavesTheFollowingTypeFollowerUnconsumed() throws {
        let fixture = parse("List<Outer<T,>, out Map<*, U>> tail")
        let parsed = try #require(fixture.result)
        #expect(fixture.tokens[parsed.consumed].kind == .identifier(fixture.interner.intern("tail")))
        #expect(fixture.diagnostics.diagnostics.isEmpty)
    }

    private func parse(_ source: String) -> Fixture {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let arena = ASTArena()
        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        )
        return Fixture(
            result: result,
            tokens: tokens,
            arena: arena,
            interner: lexed.interner,
            diagnostics: lexed.diagnostics
        )
    }
}
#endif
