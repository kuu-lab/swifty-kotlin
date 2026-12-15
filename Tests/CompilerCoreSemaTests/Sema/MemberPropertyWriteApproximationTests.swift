@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct MemberPropertyWriteApproximationTests {
    @Test func nullableProjectedAssignmentsUseTheWriteBound() throws {
        _ = try semaContext(from: """
        class Box<T>(var value: T?)
        fun accept(box: Box<out Int>, other: Box<in Int>) {
            box.value = null
            other.value = 1
        }
        fun reject(box: Box<out Int>) { box.value = 1 }
        """, expecting: [.error("KSWIFTK-SEMA-0470")], includeStdlib: false)
    }

    @Test func functionInputsFlipTheBoundAndKeepNullability() {
        let fixture = Fixture()
        let types = fixture.types
        let integer = types.make(.primitive(.int, .nonNull))
        let declared = types.make(.functionType(FunctionType(
            contextReceivers: [fixture.parameter(0, .nullable)],
            receiver: fixture.parameter(0),
            params: [fixture.parameter(0, .platformType)],
            returnType: fixture.parameter(0, .nullable),
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )))

        let result = fixture.writeType(declared, receiver: [.out(integer)])
        #expect(types.kind(of: result) == .functionType(FunctionType(
            contextReceivers: [types.makeNullable(integer)],
            receiver: integer,
            params: [types.withNullability(.platformType, for: integer)],
            returnType: types.nullableNothingType,
            isSuspend: true,
            isCallableReference: true,
            nullability: .nullable,
            throws: [types.anyType]
        )))
    }

    @Test func nominalArgumentsFollowBothKindsOfVariance() {
        let fixture = Fixture()
        let types = fixture.types
        let nominal = fixture.nominal("Container")
        types.setNominalTypeParameterVariances([.out, .in, .invariant, .out, .in], for: nominal)
        let parameter = fixture.parameter(0)
        let integer = types.make(.primitive(.int, .nonNull))
        let declared = types.make(.classType(ClassType(
            classSymbol: nominal,
            args: [.invariant(parameter), .invariant(parameter), .star, .in(parameter), .out(parameter)],
            enclosingTypeArgs: [.invariant(parameter)]
        )))
        let result = fixture.writeType(declared, receiver: [.out(integer)])
        #expect(types.kind(of: result) == .classType(ClassType(
            classSymbol: nominal,
            args: [.invariant(types.nothingType), .invariant(integer), .star, .in(integer), .out(types.nothingType)],
            enclosingTypeArgs: [.invariant(parameter)]
        )))

        let invariant = fixture.nominal("Invariant")
        let nullableInvariant = types.make(.classType(ClassType(
            classSymbol: invariant, args: [.invariant(parameter)], nullability: .nullable
        )))
        #expect(fixture.writeType(nullableInvariant, receiver: [.out(integer)]) == types.nullableNothingType)
    }

    @Test func kClassApproximationUsesProjectionAvailabilityAndTheLowerBound() {
        let fixture = Fixture()
        let types = fixture.types
        let integer = types.make(.primitive(.int, .nonNull))
        let nullableInteger = types.makeNullable(integer)
        let declared = types.makeKClassType(argument: fixture.parameter(0, .nullable), nullability: .nullable)
        let function = types.make(.functionType(FunctionType(params: [declared], returnType: types.unitType)))
        func input(afterWritingTo receiver: TypeArg) -> TypeID? {
            guard case let .functionType(result) = types.kind(of: fixture.writeType(function, receiver: [receiver])) else {
                return nil
            }
            return result.params.first
        }

        #expect(fixture.writeType(declared, receiver: [.out(integer)]) == types.nullableNothingType)
        #expect(input(afterWritingTo: .out(integer)) == types.nullableAnyType)
        #expect(input(afterWritingTo: .invariant(integer)) == types.makeKClassType(
            argument: nullableInteger, nullability: .nullable
        ))

        let kClass = fixture.nominal("KClass")
        types.kClassInterfaceSymbol = kClass
        #expect(input(afterWritingTo: .out(integer)) == types.make(.classType(ClassType(
            classSymbol: kClass, args: [.out(nullableInteger)], nullability: .nullable
        ))))
        #expect(input(afterWritingTo: .in(integer)) == types.make(.classType(ClassType(
            classSymbol: kClass, args: [.in(nullableInteger)], nullability: .nullable
        ))))
    }

    @Test func cyclesUseTheCurrentBoundWithoutMarkingSiblingOccurrences() {
        let fixture = Fixture()
        let types = fixture.types
        let first = fixture.parameter(0)
        let second = fixture.parameter(1)
        let declared = types.make(.functionType(FunctionType(params: [first, first], returnType: first)))
        let result = fixture.writeType(declared, receiver: [.invariant(second), .invariant(first)])
        #expect(types.kind(of: result) == .functionType(FunctionType(
            params: [types.nullableAnyType, types.nullableAnyType],
            returnType: types.nothingType
        )))
        #expect(fixture.writeType(first, receiver: [.invariant(first)]) == first)

        let integer = types.make(.primitive(.int, .nonNull))
        let acyclic = fixture.writeType(declared, receiver: [.invariant(second), .invariant(integer)])
        #expect(types.kind(of: acyclic) == .functionType(FunctionType(params: [integer, integer], returnType: integer)))
    }

    private struct Fixture {
        let setup: HelpersFixture
        let owner: SymbolID
        let property: SymbolID
        let parameters: [SymbolID]

        var types: TypeSystem { setup.types }

        init() {
            let setup = makeHelpersFixture()
            self.setup = setup
            let box = setup.interner.intern("Box")
            owner = setup.symbols.define(kind: .class, name: box, fqName: [box], declSite: nil, visibility: .public)
            let value = setup.interner.intern("value")
            property = setup.symbols.define(
                kind: .property, name: value, fqName: [box, value], declSite: nil, visibility: .public
            )
            parameters = ["T", "U"].map {
                let name = setup.interner.intern($0)
                return setup.symbols.define(
                    kind: .typeParameter, name: name, fqName: [box, name], declSite: nil, visibility: .public
                )
            }
            setup.symbols.setParentSymbol(owner, for: property)
            setup.types.setNominalTypeParameterSymbols(parameters, for: owner)
        }

        func parameter(_ index: Int, _ nullability: Nullability = .nonNull) -> TypeID {
            types.make(.typeParam(TypeParamType(symbol: parameters[index], nullability: nullability)))
        }

        func nominal(_ spelling: String) -> SymbolID {
            let name = setup.interner.intern(spelling)
            return setup.symbols.define(kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public)
        }

        func writeType(_ declared: TypeID, receiver: [TypeArg]) -> TypeID {
            setup.symbols.setPropertyType(declared, for: property)
            return TypeCheckHelpers().memberPropertyWriteType(
                symbol: property,
                receiverType: types.make(.classType(ClassType(classSymbol: owner, args: receiver))),
                fallback: types.errorType,
                sema: setup.sema
            )
        }
    }
}
