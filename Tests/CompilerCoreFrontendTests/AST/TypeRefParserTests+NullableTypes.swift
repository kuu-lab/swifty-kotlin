#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeRefParserTests {
    @Test
    func nullableGroupedFunctionPreservesAnnotationAndFunctionBinding() throws {
        let lexed = lex("context(C) suspend (@Outer(1) (@Inner(2) context(D) E.(P) -> R?))?")
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena)
        guard case let .annotated(outerBase, outer) = arena.typeRef(root),
              case let .annotated(innerBase, inner) = arena.typeRef(outerBase),
              case let .functionType(contexts, receiver, params, returnType, isSuspend, nullable) =
                  arena.typeRef(innerBase)
        else {
            Issue.record("Expected two annotation layers around the function")
            return
        }

        #expect(outer.map(\.name) == ["Outer"])
        #expect(outer.map(\.arguments) == [["1"]])
        #expect(inner.map(\.name) == ["Inner"])
        #expect(inner.map(\.arguments) == [["2"]])
        #expect(innerBase.rawValue < outerBase.rawValue)
        #expect(outerBase.rawValue < root.rawValue)
        #expect(isSuspend)
        #expect(nullable)
        #expect(contexts.map { arena.typeRef($0) } == [
            .named(path: [lexed.interner.intern("C")], args: [], nullable: false),
            .named(path: [lexed.interner.intern("D")], args: [], nullable: false),
        ])
        let receiverID = try #require(receiver)
        #expect(arena.typeRef(receiverID) == .named(path: [lexed.interner.intern("E")], args: [], nullable: false))
        #expect(params.map { arena.typeRef($0) } == [
            .named(path: [lexed.interner.intern("P")], args: [], nullable: false),
        ])
        #expect(arena.typeRef(returnType) == .named(path: [lexed.interner.intern("R")], args: [], nullable: true))
    }

    @Test(arguments: [
        ("(@A (() -> R))?", true, false),
        ("@A () -> R?", false, true),
    ])
    func nullableFunctionSuffixBindsToTheExpectedASTNode(
        _ source: String, functionNullable: Bool, returnNullable: Bool
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena)
        guard case let .annotated(base, annotations) = arena.typeRef(root),
              case let .functionType(_, _, _, returnType, _, nullable) = arena.typeRef(base)
        else {
            Issue.record("Expected an annotated function type")
            return
        }
        #expect(annotations.map(\.name) == ["A"])
        #expect(nullable == functionNullable)
        #expect(arena.typeRef(returnType) == .named(
            path: [lexed.interner.intern("R")], args: [], nullable: returnNullable
        ))
    }

    @Test
    func repeatedNullableSuffixReusesLeafAndRewrapsAnnotations() throws {
        let lexed = lex("(@A(1) Outer<P>.Inner<Q>?)?")
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena, options: .expressionInline)
        let refs = arena.snapshot().typeRefs
        try #require(refs.count >= 2)
        guard case let .annotated(originalBase, originalAnnotations) = refs[refs.count - 2],
              case let .annotated(newBase, newAnnotations) = arena.typeRef(root),
              case let .qualifiedNamed(segments, nullable) = arena.typeRef(newBase)
        else {
            Issue.record("Expected a reused qualified type with a new annotation wrapper")
            return
        }
        #expect(newBase == originalBase)
        #expect(newAnnotations == originalAnnotations)
        #expect(root.rawValue == Int32(refs.count - 1))
        #expect(nullable)
        #expect(segments.map(\.name) == [lexed.interner.intern("Outer"), lexed.interner.intern("Inner")])
        #expect(segments.map { $0.args.count } == [1, 1])
    }

    @Test(arguments: ["(T?)?", "(T & Any)?"])
    func nullableVariantReusesAnExistingNamedOrIntersectionID(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena, options: .expressionInline)
        #expect(arena.snapshot().typeRefs.count == (source == "(T?)?" ? 2 : 3))
        switch arena.typeRef(root) {
        case .named(_, _, true):
            #expect(source == "(T?)?")
            #expect(root.rawValue == 1)
        case let .intersection(parts):
            #expect(source == "(T & Any)?")
            #expect(root.rawValue == 2)
            #expect(parts.map(\.rawValue) == [0, 1])
        default:
            Issue.record("Expected an existing nullable named type or intersection")
        }
    }

    private func parseNullableType(
        _ lexed: (tokens: [Token], interner: StringInterner, diagnostics: DiagnosticEngine),
        in arena: ASTArena,
        options: TypeRefParserCore.Options = .declaration
    ) throws -> TypeRefID {
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: options,
            diagnostics: lexed.diagnostics
        ))
        #expect(result.consumed == lexed.tokens.count - 1)
        #expect(!lexed.diagnostics.hasError)
        return result.ref
    }
}
#endif
