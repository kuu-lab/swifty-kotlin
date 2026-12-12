@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BuilderReceiverConstraintsLeanMigrationTests {
    @Test func sessionGateDistinguishesOrdinaryAndMemberExtensions() {
        #expect(LeanParser.builderReceiverSessionIsOpen(finalized: false))
        #expect(!LeanParser.builderReceiverSessionIsOpen(finalized: true))
        #expect(!LeanParser.builderReceiverSessionIsOpen(finalized: false, classTypeParameterCount: 0))
        #expect(LeanParser.builderReceiverSessionIsOpen(finalized: false, classTypeParameterCount: 1))
        #expect(!LeanParser.builderReceiverSessionIsOpen(finalized: true, classTypeParameterCount: 1))
    }

    @Test func receiverReferenceUsesProjectedAndEnclosingTypesButSkipsCapturesAndThrows() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 17)
        let variables = [symbol: TypeVarID(rawValue: 1)]
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: parameter)
        )))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 18),
            args: [.star],
            enclosingTypeArgs: [.in(parameter)]
        )))
        let nested = types.makeKClassType(argument: types.make(.intersection([types.stringType, enclosing])))
        let withReference = types.make(.functionType(FunctionType(
            contextReceivers: [nested], receiver: captured, params: [], returnType: types.intType
        )))
        let withoutReference = types.make(.functionType(FunctionType(
            receiver: captured, params: [], returnType: types.intType, throws: [parameter]
        )))

        #expect(LeanParser.builderReceiverReferencesSession(withReference, variables: variables, types: types))
        #expect(!LeanParser.builderReceiverReferencesSession(withoutReference, variables: variables, types: types))
        #expect(!LeanParser.builderReceiverReferencesSession(parameter, variables: [:], types: types))
    }

    @Test func batchPreservesOrderedConstraintsAndRequiresSurvivingDirectEvidence() throws {
        let types = TypeSystem()
        let ownedSymbol = SymbolID(rawValue: 3)
        let foreignSymbol = SymbolID(rawValue: 4)
        let sessionVariable = TypeVarID(rawValue: 9)
        let freshVariable = TypeVarID(rawValue: 10)
        let variables = [ownedSymbol: sessionVariable]
        let owned = types.make(.typeParam(TypeParamType(symbol: ownedSymbol)))
        let foreign = types.make(.typeParam(TypeParamType(symbol: foreignSymbol)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: foreignSymbol,
            capture: CapturedTypeBounds(identity: 2, lower: types.nothingType, upper: foreign)
        )))
        let throwsForeign = types.make(.functionType(FunctionType(
            params: [], returnType: types.intType, throws: [foreign]
        )))

        let concrete = VariableConstraint(kind: .subtype, left: .type(types.intType), right: .type(types.intType))
        let foreignEvidence = VariableConstraint(kind: .equal, left: .variable(sessionVariable), right: .type(throwsForeign))
        let nestedEvidence = VariableConstraint(kind: .equal, left: .type(owned), right: .variable(freshVariable))
        let blame = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: 4),
            end: SourceLocation(file: FileID(rawValue: 0), offset: 8)
        )
        let directEvidence = VariableConstraint(
            kind: .subtype, left: .type(captured), right: .variable(sessionVariable),
            blameRange: blame, origin: .callArgument, integerLiteral: .signed(1)
        )

        let selected = try #require(LeanParser.selectBuilderReceiverConstraints(
            [concrete, foreignEvidence, nestedEvidence, directEvidence, concrete],
            variables: variables, types: types
        ))
        #expect(selected.map(\.left) == [concrete.left, nestedEvidence.left, directEvidence.left, concrete.left])
        #expect(selected.map(\.right) == [concrete.right, nestedEvidence.right, directEvidence.right, concrete.right])
        #expect(selected.map(\.origin) == [.general, .general, .callArgument, .general])
        #expect(selected.map(\.blameRange) == [nil, nil, blame, nil])
        #expect(selected.map(\.integerLiteral) == [nil, nil, .signed(1), nil])
        #expect(LeanParser.selectBuilderReceiverConstraints(
            [concrete, foreignEvidence, nestedEvidence], variables: variables, types: types
        ) == nil)
    }

    @Test func memberExtensionReceiverInfersOuterAndInnerTypeArguments() throws {
        let context = try semaContext(from: """
        interface Outcome<out V, out E>
        interface Scope<E> {
            fun <V> Outcome<V, E>.bind(): V
        }
        fun <V, E> binding(block: Scope<E>.() -> V): Outcome<V, E> = null as Outcome<V, E>
        fun parse(): Outcome<Int, String> = null as Outcome<Int, String>
        fun inferred() = binding { parse().bind() + 1 }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let inferred = try #require(sema.symbols.lookup(fqName: [context.interner.intern("inferred")]))
        let signature = try #require(sema.symbols.functionSignature(for: inferred))
        let outcome = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Outcome")]))
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: outcome,
            args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)]
        )))
        #expect(signature.returnType == expected)
    }
}
