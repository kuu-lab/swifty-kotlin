@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotatedFunctionTypeLeanTests {
    private let types = TypeSystem()
    private let symbols = SymbolTable()
    private let interner = StringInterner()
    private let diagnostics = DiagnosticEngine()

    private let extensionAnnotation = AnnotationNode(name: "kotlin.ExtensionFunctionType")

    private func contextAnnotation(_ arguments: [String]) -> AnnotationNode {
        AnnotationNode(name: "kotlin.ContextFunctionTypeParams", arguments: arguments)
    }

    private func normalize(_ type: TypeID, annotations: [AnnotationNode]) -> TypeID {
        ExtensionFunctionTypeSupport.normalizeAnnotatedType(
            baseType: type,
            annotations: annotations,
            symbols: symbols,
            types: types,
            interner: interner,
            diagnostics: diagnostics
        )
    }

    private func functionClass(arity: Int, arguments: [TypeArg], nullability: Nullability = .nonNull) -> TypeID {
        let name = interner.intern("Function\(arity)")
        let symbol = symbols.define(kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public)
        return types.make(.classType(ClassType(classSymbol: symbol, args: arguments, nullability: nullability)))
    }

    @Test
    func projectedArgumentsKeepTheirOrderAndLastContextAnnotationWins() {
        let base = functionClass(arity: 3, arguments: [
            .in(types.stringType), .star, .out(types.intType),
            .invariant(types.booleanType), .out(types.unitType),
        ], nullability: .nullable)
        let normalized = normalize(base, annotations: [
            contextAnnotation(["-1"]), extensionAnnotation, contextAnnotation(["count = 1"]),
        ])
        #expect(types.kind(of: normalized) == .functionType(FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [types.booleanType],
            returnType: types.unitType,
            isSuspend: false,
            nullability: .nullable
        )))
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func arityThenArgumentCountThenReceiverDeterminesDiagnostic() {
        let base = functionClass(arity: 1, arguments: [.star, .invariant(types.unitType)])
        #expect(normalize(base, annotations: [extensionAnnotation, contextAnnotation(["2"])]) == types.errorType)
        #expect(normalize(base, annotations: [extensionAnnotation, contextAnnotation(["1"])]) == types.errorType)
        #expect(diagnostics.diagnostics.map(\.message) == [
            "ContextFunctionTypeParams count 2 exceeds Function1 arity.",
            "ContextFunctionTypeParams with ExtensionFunctionType requires Function1 to have exactly 2 type arguments.",
        ])
    }

    @Test(arguments: [
        ([], "ContextFunctionTypeParams requires a non-negative count argument."),
        (["-1"], "ContextFunctionTypeParams count must be a non-negative Int literal."),
        (["9223372036854775808"], "ContextFunctionTypeParams count must be a non-negative Int literal."),
    ])
    func contextArgumentIsValidatedBeforeReturningExistingFunction(
        arguments: [String],
        message: String
    ) {
        let base = types.make(.functionType(FunctionType(
            params: [], returnType: types.unitType, isSuspend: true, nullability: .nonNull
        )))
        #expect(normalize(base, annotations: [contextAnnotation(arguments)]) == types.errorType)
        #expect(normalize(base, annotations: [contextAnnotation(["1"])]) == base)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-SEMA-CONTEXT-FN-TYPE"])
        #expect(diagnostics.diagnostics.map(\.message) == [message])
    }

    @Test
    func maximumFunctionArityReportsExpectedCountWithoutOverflow() throws {
        _ = try semaContext(
            from: """
            annotation class ExtensionFunctionType
            interface Function9223372036854775807<T>
            interface Host {
                val block: @ExtensionFunctionType Function9223372036854775807<Unit>
            }
            """,
            expecting: [.error(
                "KSWIFTK-SEMA-EXTFN-TYPE",
                containing: "Function9223372036854775807 to have exactly 9223372036854775808 type arguments."
            )],
            includeStdlib: false
        )
    }
}
