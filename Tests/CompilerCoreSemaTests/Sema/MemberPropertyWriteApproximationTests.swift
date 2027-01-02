@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing
import Foundation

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

    @Test func memberLookupPreservesReadTypeAndOptionalWriteSymbol() throws {
        let fixture = Fixture()
        let setup = fixture.setup
        let integer = fixture.types.intType
        let receiver = fixture.types.make(.classType(ClassType(
            classSymbol: fixture.owner, args: [.invariant(integer), .invariant(integer)]
        )))
        let readOnlyName = setup.interner.intern("value")
        let writableName = setup.interner.intern("writable")
        let writable = setup.symbols.define(
            kind: .property, name: writableName,
            fqName: [setup.interner.intern("Box"), writableName],
            declSite: nil, visibility: .public, flags: [.mutable]
        )
        setup.symbols.setParentSymbol(fixture.owner, for: writable)
        setup.symbols.setPropertyType(integer, for: fixture.property)
        setup.symbols.setPropertyType(integer, for: writable)
        let helpers = TypeCheckHelpers()
        let readOnly = try #require(helpers.lookupMemberPropertyForWrite(
            named: readOnlyName, receiverType: receiver, sema: setup.sema
        ))
        #expect(readOnly.symbol == fixture.property)
        #expect(readOnly.type == integer)
        #expect(readOnly.writeSymbol == nil)
        let readWrite = try #require(helpers.lookupMemberPropertyForWrite(
            named: writableName, receiverType: receiver, sema: setup.sema
        ))
        #expect(readWrite.symbol == writable)
        #expect(readWrite.type == integer)
        #expect(readWrite.writeSymbol == writable)
        #expect(helpers.lookupMemberPropertyForWrite(
            named: setup.interner.intern("missing"), receiverType: receiver, sema: setup.sema
        ) == nil)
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

@Suite struct ProjectedInheritedReceiverWriteTests {
    @Test(arguments: [
        "fun check(values: List<Any>) { if (values is MutableList<*>) values.add(Any()) }",
        "fun check(values: MutableList<*>) { values.add(Any()) }",
        "fun check(values: MutableList<out Number>) { values.add(1) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<out Number>) { value.put(1) }",
        "interface Read<out T>; interface Sink<T> { fun put(value: T) }; fun check(value: Read<Any>) { if (value is Sink<*>) value.put(Any()) }",
    ])
    func invariantStarChecksDoNotPermitWiderWrites(source: String) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
    @Test(arguments: [
        "fun check(values: MutableList<Any>) { values.add(Any()) }",
        "fun check(values: MutableList<in String>) { values.add(\"one\") }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<in String>) { value.put(\"one\") }",
    ])
    func invariantAndContravariantReceiversKeepWritableValues(source: String) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }


    @Test(arguments: [
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop()) }",
        "interface Sink<T> { fun put(value: T) }; fun check(value: Sink<*>) { value.put(stop()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(second = stop(), first = stop()) }",
    ])
    func projectedInputsAcceptOnlyNonReturningArguments(source: String) throws {
        try check(source, accepted: true)
    }

    @Test(arguments: [
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(nullableStop()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop(), Any()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(second = Any(), first = stop()) }",
        "interface Sink<T> { fun put(vararg values: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop(), Any()) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<in String>) { value.put(Any()) }",
    ])
    func bottomArgumentsDoNotHideOtherInvalidWrites(source: String) throws {
        try check(source, accepted: false)
    }

    @Test(arguments: [
        "interface Cell<T> { fun put(value: T); fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<in String>): Any? { value.put(\"one\"); return value.get() }",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<out Number>): Number = value.get()",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<String>): String = value.get()",
        "interface Cell<out T> { fun put(value: @UnsafeVariance T): T }; interface Child<out T>: Cell<T>; fun check(value: Child<*>): Any? = value.put(Any())",
    ])
    func inheritedReadsAndUnsafeVarianceKeepTheirBounds(source: String) throws {
        try check(source, accepted: true)
    }

    @Test(arguments: [
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<in String>): String = value.get()",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T?>; fun check(value: Child<out Number>): Number = value.get()",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<out Number>) { value.put(1) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(Any()) }",
    ])
    func inheritedProjectionsDoNotWidenWritesOrNarrowReads(source: String) throws {
        try check(source, accepted: false)
    }

    @Test(arguments: [
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T?>; fun check(value: Child<out Number>): Number? = value.get()",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<out Number>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(nullableStop()) }",
    ])
    func explicitlyNullableSupertypeInputsKeepNullWritable(source: String) throws {
        try check(source, accepted: true)
    }

    private func check(_ source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource("""
        fun stop(): Nothing = throw IllegalStateException()
        fun nullableStop(): Nothing? = null
        \(source)
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError != accepted, "\(ctx.diagnostics.diagnostics)")
    }
}
