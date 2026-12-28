@testable import CompilerCore
import Foundation
import Testing

@Suite
struct SnapshotTypeReferenceLeanTests {
    private struct Fixture {
        let types = TypeSystem()
        let codec: SemaSnapshotCodec
        let classSymbol: SymbolID
        let parameter: SymbolID

        init(shiftSymbols: Bool = false) {
            let names = StringInterner()
            let symbols = SymbolTable()
            if shiftSymbols {
                let padding = names.intern("Padding")
                _ = symbols.define(kind: .class, name: padding, fqName: [padding], declSite: nil, visibility: .public)
            }
            let box = names.intern("Box")
            classSymbol = symbols.define(kind: .class, name: box, fqName: [box], declSite: nil, visibility: .public)
            let typeParameter = names.intern("T")
            parameter = symbols.define(
                kind: .typeParameter, name: typeParameter, fqName: [box, typeParameter], declSite: nil, visibility: .private
            )
            codec = SemaSnapshotCodec(
                interner: names, symbols: symbols, types: types, localSymbols: [classSymbol, parameter]
            )
        }

        func representableTypes() -> [(TypeID, SnapshotType)] {
            let integer = types.make(.primitive(.int, .nullable))
            let integerRef = SnapshotType.primitive(.int, .nullable)
            let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
            let parameterRef = SnapshotType.typeParam(.local(1), .nullable)
            let nominal = types.make(.classType(ClassType(
                classSymbol: classSymbol, args: [.star, .out(integer), .invariant(parameterType)],
                enclosingTypeArgs: [.in(parameterType)], nullability: .platformType
            )))
            let nominalRef = SnapshotType.classType(
                .local(0), args: [.star, .out(integerRef), .invariant(parameterRef)],
                enclosingArgs: [.in(parameterRef)], .platformType
            )
            let intersection = types.make(.intersection([parameterType, nominal]))
            let intersectionRef = SnapshotType.intersection([parameterRef, nominalRef])
            let kClass = types.make(.kClassType(KClassType(argument: intersection, nullability: .nullable)))
            let kClassRef = SnapshotType.kClass(intersectionRef, .nullable)
            let inner = types.make(.functionType(FunctionType(params: [], returnType: nominal, isSuspend: true)))
            let innerRef = SnapshotType.function(
                contextReceivers: [], receiver: nil, params: [], returnType: nominalRef,
                isSuspend: true, isCallableReference: false, nullability: .nonNull, throwsTypes: []
            )
            let outer = types.make(.functionType(FunctionType(
                contextReceivers: [nominal, integer], receiver: parameterType,
                params: [inner, kClass], returnType: intersection,
                isSuspend: true, isCallableReference: true, nullability: .nullable, throws: [nominal, kClass]
            )))
            let outerRef = SnapshotType.function(
                contextReceivers: [nominalRef, integerRef], receiver: parameterRef,
                params: [innerRef, kClassRef], returnType: intersectionRef,
                isSuspend: true, isCallableReference: true, nullability: .nullable, throwsTypes: [nominalRef, kClassRef]
            )
            return [
                (types.make(.error), .error),
                (types.make(.unit), .unit),
                (types.make(.nullableUnit), .nullableUnit),
                (types.make(.platformUnit), .platformUnit),
                (types.make(.nothing(.nullable)), .nothing(.nullable)),
                (types.make(.any(.nonNull)), .any(.nonNull)),
                (types.make(.stringStruct(.platformType)), .stringStruct(.platformType)),
                (integer, integerRef),
                (parameterType, parameterRef),
                (nominal, nominalRef),
                (intersection, intersectionRef),
                (kClass, kClassRef),
                (inner, innerRef),
                (outer, outerRef),
            ]
        }
    }

    @Test
    func roundtripPreservesDiscriminatorsAndNestedPayloadsAcrossCompilations() throws {
        let source = Fixture()
        let target = Fixture(shiftSymbols: true)
        _ = target.types.make(.kClassType(KClassType(argument: target.types.unitType)))
        let expectedInTarget = target.representableTypes()
        #expect(source.parameter != target.parameter)

        for ((live, expected), (targetLive, _)) in zip(source.representableTypes(), expectedInTarget) {
            let snapshot = try #require(source.codec.encode(type: live))
            #expect(snapshot == expected)
            let data = try JSONEncoder().encode(snapshot)
            let decoded = try JSONDecoder().decode(SnapshotType.self, from: data)
            #expect(decoded == expected)
            #expect(target.codec.decode(type: decoded) == targetLive)
            #expect(target.codec.encode(type: targetLive) == expected)
        }
    }

    @Test
    func rejectsUnresolvedClassAndTypeParameterSymbols() {
        let fixture = Fixture()
        let missingID = SymbolID(rawValue: 99)
        let missingRef = SnapshotSymbol.global(key: "missing", fqName: ["Missing"])
        let missingClass = fixture.types.make(.classType(ClassType(
            classSymbol: missingID, args: [], nullability: .nonNull
        )))
        let missingParameter = fixture.types.make(.typeParam(TypeParamType(symbol: missingID, nullability: .nonNull)))

        #expect(fixture.codec.encode(type: missingClass) == nil)
        #expect(fixture.codec.encode(type: missingParameter) == nil)
        #expect(fixture.codec.decode(type: .classType(missingRef, args: [], enclosingArgs: [], .nonNull)) == nil)
        #expect(fixture.codec.decode(type: .typeParam(missingRef, .nonNull)) == nil)
    }

    @Test
    func rejectsUnresolvedChildrenAndUnsupportedCapturesInEveryNestedPosition() {
        let fixture = Fixture()
        let good = fixture.types.unitType
        let missing = fixture.types.make(.typeParam(TypeParamType(
            symbol: SymbolID(rawValue: 99), nullability: .nullable
        )))
        let capture = fixture.types.make(.typeParam(TypeParamType(
            symbol: fixture.parameter, nullability: .nullable,
            capture: CapturedTypeBounds(identity: 1, lower: good, upper: good)
        )))
        #expect(fixture.codec.encode(type: capture) == nil)

        for invalid in [missing, capture] {
            let rejected: [(String, TypeKind)] = [
                ("class argument", .classType(ClassType(
                    classSymbol: fixture.classSymbol, args: [.star, .out(invalid)], nullability: .nonNull
                ))),
                ("enclosing class argument", .classType(ClassType(
                    classSymbol: fixture.classSymbol, args: [], enclosingTypeArgs: [.in(invalid)], nullability: .nonNull
                ))),
                ("function context receiver", .functionType(FunctionType(
                    contextReceivers: [good, invalid], params: [], returnType: good
                ))),
                ("function receiver", .functionType(FunctionType(receiver: invalid, params: [], returnType: good))),
                ("function parameter", .functionType(FunctionType(params: [good, invalid], returnType: good))),
                ("function return type", .functionType(FunctionType(params: [], returnType: invalid))),
                ("function throws type", .functionType(FunctionType(params: [], returnType: good, throws: [good, invalid]))),
                ("intersection part", .intersection([good, invalid])),
                ("kClass argument", .kClassType(KClassType(argument: invalid))),
            ]
            for (field, kind) in rejected {
                let id = fixture.types.make(kind)
                #expect(fixture.codec.encode(type: id) == nil, "\(field)")
                #expect(fixture.codec.encode(type: id) == nil, "cached \(field)")
            }
        }

        let invalid = SnapshotType.typeParam(.local(99), .nullable)
        let rejected: [(String, SnapshotType)] = [
            ("class argument", .classType(.local(0), args: [.star, .out(invalid)], enclosingArgs: [], .nonNull)),
            ("enclosing class argument", .classType(.local(0), args: [], enclosingArgs: [.in(invalid)], .nonNull)),
            ("function context receiver", function(contextReceivers: [.unit, invalid])),
            ("function receiver", function(receiver: invalid)),
            ("function parameter", function(params: [.unit, invalid])),
            ("function return type", function(returnType: invalid)),
            ("function throws type", function(throwsTypes: [.unit, invalid])),
            ("intersection part", .intersection([.unit, invalid])),
            ("kClass argument", .kClass(invalid, .nonNull)),
        ]
        for (field, snapshot) in rejected {
            #expect(fixture.codec.decode(type: snapshot) == nil, "\(field)")
        }
    }

    @Test
    func optionalCallBindingSymbolsDistinguishAbsenceFromUnrepresentablePresence() throws {
        let source = Fixture()
        let target = Fixture(shiftSymbols: true)
        let states: [(live: SymbolID?, ref: SnapshotSymbol?, restored: SymbolID?, valid: Bool)] = [
            (nil, nil, nil, true),
            (source.parameter, .local(1), target.parameter, true),
            (SymbolID(rawValue: 99), .local(99), nil, false),
        ]

        // Synthetic local IDs isolate the codec's presence/representability
        // contract independently of actual call applicability.
        for owner in states {
            for dispatch in states {
                let binding = CallBinding(
                    chosenCallee: source.classSymbol, substitutedTypeArguments: [source.types.unitType],
                    parameterMapping: [1: 2, 0: 3], contextParameterArgumentMapping: [0: 1],
                    defaultArgumentOwner: owner.live, dispatchReceiverSymbol: dispatch.live,
                    isCallableReferenceAdapter: true, hidesKCallable: true,
                    boundContextParameterTypes: [source.types.unitType]
                )
                let expected = SnapshotCallBinding(
                    chosenCallee: .local(0), substitutedTypeArguments: [.unit],
                    parameterMapping: [SnapshotIndexPair(from: 0, to: 3), SnapshotIndexPair(from: 1, to: 2)],
                    contextParameterArgumentMapping: [SnapshotIndexPair(from: 0, to: 1)],
                    defaultArgumentOwner: owner.ref, dispatchReceiverSymbol: dispatch.ref,
                    isCallableReferenceAdapter: true, hidesKCallable: true,
                    boundContextParameterTypes: [.unit]
                )

                if owner.valid && dispatch.valid {
                    let encoded = try #require(source.codec.encode(callBinding: binding))
                    #expect(encoded == expected)
                    let data = try JSONEncoder().encode(encoded)
                    let persisted = try JSONDecoder().decode(SnapshotCallBinding.self, from: data)
                    let decoded = try #require(target.codec.decode(callBinding: persisted))
                    #expect(decoded.chosenCallee == target.classSymbol)
                    #expect(decoded.defaultArgumentOwner == owner.restored)
                    #expect(decoded.dispatchReceiverSymbol == dispatch.restored)
                    #expect(decoded.parameterMapping == [0: 3, 1: 2])
                    #expect(decoded.contextParameterArgumentMapping == [0: 1])
                    #expect(decoded.boundContextParameterTypes == [target.types.unitType])
                    #expect(decoded.isCallableReferenceAdapter && decoded.hidesKCallable)
                } else {
                    #expect(source.codec.encode(callBinding: binding) == nil)
                    #expect(target.codec.decode(callBinding: expected) == nil)
                }
            }
        }
    }

    private func function(
        contextReceivers: [SnapshotType] = [], receiver: SnapshotType? = nil, params: [SnapshotType] = [],
        returnType: SnapshotType = .unit, throwsTypes: [SnapshotType] = []
    ) -> SnapshotType {
        .function(
            contextReceivers: contextReceivers, receiver: receiver, params: params, returnType: returnType,
            isSuspend: false, isCallableReference: false, nullability: .nonNull, throwsTypes: throwsTypes
        )
    }
}
