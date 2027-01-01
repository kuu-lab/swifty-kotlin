@testable import CompilerCore
import Testing
import Foundation

@Suite
struct TypeSystemTests {
    // MARK: - Built-in Types

    @Test
    func sharedPrimitiveVocabularyKeepsCoreSourceAndCodableContract() throws {
        let cases: [(CompilerCore.PrimitiveType, String, String, Bool)] = [
            (.boolean, "boolean", "Boolean", false), (.char, "char", "Char", false),
            (.int, "int", "Int", false), (.long, "long", "Long", true),
            (.float, "float", "Float", true), (.double, "double", "Double", true),
            (.uint, "uint", "UInt", false), (.ulong, "ulong", "ULong", true),
            (.ubyte, "ubyte", "UByte", false), (.ushort, "ushort", "UShort", false),
            (.byte, "byte", "Byte", false), (.short, "short", "Short", false),
        ]
        for (primitive, rawValue, kotlinName, sentinelCollision) in cases {
            #expect(primitive.rawValue == rawValue)
            #expect(primitive.kotlinName == kotlinName)
            #expect(primitive.rawValueCollidesWithNullSentinel == sentinelCollision)
            #expect(CompilerCore.PrimitiveType(rawValue: rawValue) == primitive)
            let encoded = try JSONEncoder().encode(primitive)
            #expect(String(decoding: encoded, as: UTF8.self) == "\"\(rawValue)\"")
            #expect(try JSONDecoder().decode(CompilerCore.PrimitiveType.self, from: encoded) == primitive)
        }
    }

    @Test
    func testBuiltInTypesArePreInitialized() {
        let ts = TypeSystem()
        #expect(ts.kind(of: ts.errorType) == .error)
        #expect(ts.kind(of: ts.unitType) == .unit)
        #expect(ts.kind(of: ts.nothingType) == .nothing(.nonNull))
        #expect(ts.kind(of: ts.nullableNothingType) == .nothing(.nullable))
        #expect(ts.kind(of: ts.anyType) == .any(.nonNull))
        #expect(ts.kind(of: ts.nullableAnyType) == .any(.nullable))
        // makeNullable / makeNonNullable round-trip for Nothing
        #expect(ts.makeNullable(ts.nothingType) == ts.nullableNothingType)
        #expect(ts.makeNonNullable(ts.nullableNothingType) == ts.nothingType)
    }

    @Test
    func importedStarSubtypeUsesExactOwnerSlotNotSharedBinder() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let binder = SymbolID(rawValue: -1002883)
        func owner(_ name: String, _ bounds: [[TypeID]]?) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(kind: .class, name: id, fqName: [id],
                                        declSite: nil, visibility: .public, flags: [.importedLibrary])
            types.setNominalTypeParameterSymbols([binder], for: symbol)
            types.setNominalTypeParameterVariances([.invariant], for: symbol)
            if let bounds { types.setNominalTypeParameterUpperBounds(bounds, for: symbol) }
            return symbol
        }
        let left = owner("Left", [[types.booleanType]])
        let right = owner("Right", [[types.byteType]])
        let empty = owner("Empty", [[]])
        let missing = owner("Missing", nil)
        func applied(_ owner: SymbolID, _ argument: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [argument])))
        }
        // Deliberately pollute the shared producer-local symbol with another bound.
        symbols.setTypeParameterUpperBounds([types.longType], for: binder)
        for (o, upper, wrong) in [(left, types.booleanType, types.byteType),
                                 (right, types.byteType, types.booleanType)] {
            let star = applied(o, .star)
            #expect(types.isSubtype(star, applied(o, .out(upper))))
            #expect(!types.isSubtype(star, applied(o, .out(wrong))))
            #expect(!types.isSubtype(star, applied(o, .out(types.longType))))
            #expect(!types.isSubtype(star, applied(o, .invariant(upper))))
            #expect(!types.isSubtype(star, applied(o, .out(types.nothingType))))
        }
        for o in [empty, missing] {
            let star = applied(o, .star)
            #expect(types.isSubtype(star, applied(o, .out(types.nullableAnyType))))
            #expect(!types.isSubtype(star, applied(o, .out(types.longType))))
        }
        #expect(symbols.typeParameterUpperBounds(for: binder) == [types.longType])
    }

    @Test
    func testStarProjectionWithNullableAnyUpperBoundUsesNullableAny() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols
        let interner = StringInterner()
        let ownerName = interner.intern("Owner")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName],
                                   declSite: nil, visibility: .private)
        let name = interner.intern("T")
        let parameter = symbols.define(
            kind: .typeParameter,
            name: name,
            fqName: [ownerName, name],
            declSite: nil,
            visibility: .private
        )
        types.setNominalTypeParameterSymbols([parameter], for: owner)
        symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: parameter)

        #expect(types.capturedTypeForStarProjection(
            parameter: parameter,
            ownerTypeParameters: [parameter],
            owner: owner, argumentIndex: 0
        ) == types.nullableAnyType)
    }

    @Test
    func importedStarCapturePrefersItsOwnerMetadataOverSharedBinderBounds() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let shared = SymbolID(rawValue: -1002883)
        func importedOwner(_ name: String) -> SymbolID {
            let interned = interner.intern(name)
            let owner = symbols.define(kind: .class, name: interned, fqName: [interned],
                                       declSite: nil, visibility: .public, flags: [.importedLibrary])
            types.setNominalTypeParameterSymbols([shared], for: owner)
            return owner
        }
        let left = importedOwner("Left")
        let right = importedOwner("Right")
        let empty = importedOwner("Empty")
        let missing = importedOwner("Missing")
        types.setNominalTypeParameterUpperBounds([[types.booleanType]], for: left)
        types.setNominalTypeParameterUpperBounds([[types.byteType]], for: right)
        types.setNominalTypeParameterUpperBounds([[]], for: empty)
        // Callable/accessor metadata can write symbol bounds using a
        // producer-local T index shared with these independently read owners.
        symbols.setTypeParameterUpperBounds([types.longType], for: shared)
        for (owner, expected) in [(left, types.booleanType), (right, types.byteType)] {
            let type = types.capturedTypeForStarProjection(
                parameter: shared, ownerTypeParameters: [shared],
                owner: owner, argumentIndex: 0
            )
            guard case let .typeParam(parameter) = types.kind(of: type) else {
                Issue.record("Expected bound capture")
                continue
            }
            #expect(parameter.capture?.lower == types.nothingType)
            #expect(parameter.capture?.upper == expected)
        }
        for owner in [empty, missing] {
            #expect(types.capturedTypeForStarProjection(
                parameter: shared, ownerTypeParameters: [shared],
                owner: owner, argumentIndex: 0
            ) == types.nullableAnyType)
        }
        #expect(symbols.typeParameterUpperBounds(for: shared) == [types.longType])

        // A real imported parameter symbol with the exact declaration parent
        // retains its bound when nominal metadata is absent (e.g. classpath).
        let declaredOwner = importedOwner("Declared")
        let name = interner.intern("T")
        let parameter = symbols.define(kind: .typeParameter, name: name,
            fqName: [interner.intern("Declared"), name], declSite: nil, visibility: .public)
        symbols.setParentSymbol(declaredOwner, for: parameter)
        types.setNominalTypeParameterSymbols([parameter], for: declaredOwner)
        symbols.setTypeParameterUpperBounds([types.stringType], for: parameter)
        let type = types.capturedTypeForStarProjection(
            parameter: parameter, ownerTypeParameters: [parameter],
            owner: declaredOwner, argumentIndex: 0
        )
        guard case let .typeParam(captured) = types.kind(of: type) else {
            Issue.record("Expected real declaration bound")
            return
        }
        #expect(captured.capture?.upper == types.stringType)
    }

    @Test
    func callbackCaptureOriginRolePreservesRemappingAndOrdinarySerialization() throws {
        let types = TypeSystem()
        let receiver = SymbolID(rawValue: 301)
        let parameter = SymbolID(rawValue: 101)
        let ordinary = CapturedTypeOrigin(receiverType: types.anyType, receiverDeclaration: receiver,
            parameter: parameter, argumentIndex: 0)
        let callback = CapturedTypeOrigin(receiverType: types.anyType, receiverDeclaration: receiver,
            parameter: parameter, argumentIndex: 0, role: .openedCallbackReceiver)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let ordinaryData = try encoder.encode(ordinary)
        let ordinaryObject = try #require(JSONSerialization.jsonObject(with: ordinaryData) as? [String: Any])
        #expect(Set(ordinaryObject.keys) == ["receiverType", "receiverDeclaration", "parameter", "argumentIndex"])
        #expect(try decoder.decode(CapturedTypeOrigin.self, from: ordinaryData) == ordinary)
        #expect(try decoder.decode(CapturedTypeOrigin.self, from: encoder.encode(callback)) == callback)

        let bounds = CapturedTypeBounds(identity: 5, lower: types.nothingType, upper: types.nullableAnyType,
            writeForbidden: true, origin: callback)
        let original = TypeKind.typeParam(TypeParamType(symbol: parameter, nullability: .nullable,
            capture: bounds, isMarkedNullableCapture: true))
        let remapped = original.mapTypes(symbols: { SymbolID(rawValue: $0.rawValue + 1) },
            captures: { $0 + 2 }, { $0 })
        guard case let .typeParam(mapped) = remapped else { Issue.record("Missing remapped capture"); return }
        #expect(mapped.capture?.origin?.role == .openedCallbackReceiver)
        #expect(mapped.capture?.origin?.receiverDeclaration == SymbolID(rawValue: 302))
        #expect(mapped.capture?.origin?.parameter == SymbolID(rawValue: 102))
        #expect(mapped.capture?.identity == 7)
        #expect(mapped.isMarkedNullableCapture)
        let ordinaryCapture = types.makeCapturedType(parameter: parameter, lower: types.nothingType,
            upper: types.nullableAnyType, writeForbidden: true, origin: ordinary)
        let callbackCapture = types.makeCapturedType(parameter: parameter, lower: types.nothingType,
            upper: types.nullableAnyType, writeForbidden: true, origin: callback)
        func marked(_ type: TypeID) -> TypeID {
            guard case let .typeParam(param) = types.kind(of: type) else { return type }
            return types.make(.typeParam(TypeParamType(symbol: param.symbol, nullability: .nullable,
                capture: param.capture, isMarkedNullableCapture: true)))
        }
        #expect(!types.isSubtype(types.nullableNothingType, ordinaryCapture))
        #expect(types.isSubtype(types.nullableNothingType, marked(ordinaryCapture)))
        #expect(!types.isSubtype(types.nullableNothingType, callbackCapture))
        #expect(!types.isSubtype(types.nullableNothingType, marked(callbackCapture)))
        #expect(types.capturedWritableLowerBound(of: marked(callbackCapture)) == types.nothingType)
        #expect(types.isSubtype(callbackCapture, types.nullableAnyType))
        #expect(types.isSubtype(types.make(.intersection([callbackCapture, types.anyType])), callbackCapture))
    }

    @Test
    func testBuiltInTypeIDsAreDistinct() {
        let ts = TypeSystem()
        let ids: [TypeID] = [ts.errorType, ts.unitType, ts.nothingType, ts.anyType, ts.nullableAnyType]
        let uniqueIDs = Set(ids)
        #expect(uniqueIDs.count == 5)
    }

    @Test
    func testNarrowedSubtypeArgsKeepsLastConcreteProjectionAndSkipsStars() {
        let types = TypeSystem()
        let child = SymbolID(rawValue: 50)
        let parent = SymbolID(rawValue: 51)
        let first = SymbolID(rawValue: 52)
        let second = SymbolID(rawValue: 53)
        let firstType = types.make(.typeParam(TypeParamType(symbol: first)))
        let secondType = types.make(.typeParam(TypeParamType(symbol: second)))
        types.setNominalTypeParameterSymbols([first, second], for: child)
        types.setNominalDirectSupertypes([parent], for: child)
        types.setNominalSupertypeTypeArgs([
            .invariant(firstType), .out(firstType), .in(firstType),
            .invariant(secondType), .star,
        ], for: child, supertype: parent)

        #expect(types.narrowedSubtypeArgs(
            forSubtype: child, givenSupertype: parent,
            supertypeArgs: [
                .invariant(types.intType), .out(types.stringType), .in(types.booleanType),
                .star, .invariant(types.unitType),
            ]
        ) == [.invariant(types.booleanType), .star])
        #expect(types.narrowedSubtypeArgs(
            forSubtype: child, givenSupertype: parent,
            supertypeArgs: [.star, .star, .star, .star, .invariant(types.unitType)]
        ) == nil)
        #expect(types.narrowedSubtypeArgs(
            forSubtype: child, givenSupertype: parent, supertypeArgs: [.star]
        ) == nil)
    }

    // MARK: - make / kind

    @Test
    func testMakeDeduplicatesIdenticalTypes() {
        let ts = TypeSystem()
        let intA = ts.make(.primitive(.int, .nonNull))
        let intB = ts.make(.primitive(.int, .nonNull))
        #expect(intA == intB)
    }

    @Test
    func testMakeDistinguishesDifferentNullability() {
        let ts = TypeSystem()
        let nonNull = ts.make(.primitive(.int, .nonNull))
        let nullable = ts.make(.primitive(.int, .nullable))
        #expect(nonNull != nullable)
    }

    @Test
    func testMakeAllPrimitiveTypes() {
        let ts = TypeSystem()
        let primitives: [PrimitiveType] = [.boolean, .char, .int, .long, .float, .double]
        for prim in primitives {
            let id = ts.make(.primitive(prim, .nonNull))
            #expect(ts.kind(of: id) == .primitive(prim, .nonNull))
        }
        #expect(ts.stringType != TypeID.invalid)
    }

    @Test
    func testKindReturnsErrorForInvalidID() {
        let ts = TypeSystem()
        #expect(ts.kind(of: TypeID(rawValue: -1)) == .error)
        #expect(ts.kind(of: TypeID(rawValue: 99999)) == .error)
    }

    @Test
    func testMakeClassType() {
        let ts = TypeSystem()
        let classType = ClassType(classSymbol: SymbolID(rawValue: 0), args: [], nullability: .nonNull)
        let id = ts.make(.classType(classType))
        if case let .classType(ct) = ts.kind(of: id) {
            #expect(ct.classSymbol == SymbolID(rawValue: 0))
            #expect(ct.nullability == .nonNull)
        } else {
            Issue.record("Expected classType")
        }
    }

    @Test
    func testMakeTypeParam() {
        let ts = TypeSystem()
        let tp = TypeParamType(symbol: SymbolID(rawValue: 1), nullability: .nullable)
        let id = ts.make(.typeParam(tp))
        if case let .typeParam(result) = ts.kind(of: id) {
            #expect(result.symbol == SymbolID(rawValue: 1))
            #expect(result.nullability == .nullable)
        } else {
            Issue.record("Expected typeParam")
        }
    }

    @Test
    func testMakeFunctionType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let ft = FunctionType(
            receiver: nil,
            params: [intType],
            returnType: intType,
            isSuspend: false,
            nullability: .nonNull
        )
        let id = ts.make(.functionType(ft))
        if case let .functionType(result) = ts.kind(of: id) {
            #expect(result.params.count == 1)
            #expect(result.receiver == nil)
            #expect(!(result.isSuspend))
        } else {
            Issue.record("Expected functionType")
        }
    }

    @Test
    func testMakeIntersectionType() {
        let ts = TypeSystem()
        let a = ts.make(.primitive(.int, .nonNull))
        let b = ts.stringType
        let id = ts.make(.intersection([a, b]))
        if case let .intersection(parts) = ts.kind(of: id) {
            #expect(parts.count == 2)
            #expect(parts.contains(a))
            #expect(parts.contains(b))
        } else {
            Issue.record("Expected intersection")
        }
    }

    // MARK: - Subtyping

    @Test
    func testSameTypeIsSubtype() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.isSubtype(intType, intType))
    }

    @Test
    func reflexiveBuiltinDisguisePreservesCanonicalInterningAndSubtypeAttribution() {
        for nullability in [Nullability.nonNull, .nullable, .platformType] {
            let ts = TypeSystem()
            let attribution = TypeCheckAttribution()
            ts.attribution = attribution
            let string = SymbolID(rawValue: 10)
            let char = SymbolID(rawValue: 11)
            let unit = SymbolID(rawValue: 12)
            let any = SymbolID(rawValue: 13)
            ts.stringClassSymbol = string
            ts.charClassSymbol = char
            ts.unitClassSymbol = unit
            ts.anyClassSymbol = any
            let unitKind: TypeKind = switch nullability {
            case .nonNull: .unit
            case .nullable: .nullableUnit
            case .platformType: .platformUnit
            }
            let cases: [(SymbolID, TypeKind)] = [
                (string, .stringStruct(nullability)),
                (char, .primitive(.char, nullability)),
                (unit, unitKind),
                (any, .any(nullability)),
            ]
            for (symbol, canonicalKind) in cases {
                let disguised = ts.make(.classType(ClassType(classSymbol: symbol, nullability: nullability)))
                let count = ts.internedTypeCount
                let kinds = ts.workerTypeKinds(since: 0)
                let oldIndex = kinds.firstIndex(of: canonicalKind)
                let expected = TypeID(rawValue: Int32(oldIndex ?? count))
                let expectedCount = count + (oldIndex == nil ? 1 : 0)
                let checks = attribution.value(.subtypeChecks)
                #expect(ts.isSubtype(disguised, disguised))
                #expect(ts.internedTypeCount == expectedCount)
                #expect(ts.kind(of: expected) == canonicalKind)
                #expect(attribution.value(.subtypeChecks) == checks + 1)
                // Distinct raw IDs must still normalize to the same canonical builtin.
                #expect(disguised != expected)
                #expect(ts.isSubtype(disguised, expected))
                #expect(ts.isSubtype(expected, disguised))
                #expect(ts.isSubtype(disguised, disguised))
                #expect(ts.internedTypeCount == expectedCount)
            }
            let normal = ts.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 20), nullability: nullability)))
            let capture = ts.makeCapturedType(parameter: SymbolID(rawValue: 21),
                                              lower: ts.nothingType, upper: ts.nullableAnyType)
            let t = ts.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 22), nullability: nullability)))
            let intersection = ts.make(.intersection([t, ts.anyType]))
            let invalid = TypeID(rawValue: -1)
            let count = ts.internedTypeCount
            let captures = ts.captureAllocationCount
            for type in [normal, capture, t, intersection, invalid, ts.intType, ts.errorType] {
                let checks = attribution.value(.subtypeChecks)
                #expect(ts.isSubtype(type, type))
                #expect(attribution.value(.subtypeChecks) == checks + 1)
                #expect(ts.internedTypeCount == count)
                #expect(ts.captureAllocationCount == captures)
            }
            #expect(!ts.isSubtype(ts.intType, ts.stringType))
            #expect(!ts.isSubtype(ts.stringType, ts.intType))
        }
    }

    @Test
    func testNothingIsSubtypeOfEverything() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.isSubtype(ts.nothingType, intType))
        #expect(ts.isSubtype(ts.nothingType, ts.anyType))
        #expect(ts.isSubtype(ts.nothingType, ts.nullableAnyType))
    }

    @Test
    func testErrorIsSubtypeOfAnything() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.isSubtype(ts.errorType, intType))
        #expect(ts.isSubtype(intType, ts.errorType))
    }

    @Test
    func testEverythingIsSubtypeOfNullableAny() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nullableInt = ts.make(.primitive(.int, .nullable))
        #expect(ts.isSubtype(intType, ts.nullableAnyType))
        #expect(ts.isSubtype(nullableInt, ts.nullableAnyType))
    }

    @Test
    func testNonNullIsSubtypeOfAny() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.isSubtype(intType, ts.anyType))
    }

    @Test
    func testNullableIsNotSubtypeOfNonNullAny() {
        let ts = TypeSystem()
        let nullableInt = ts.make(.primitive(.int, .nullable))
        #expect(!(ts.isSubtype(nullableInt, ts.anyType)))
    }

    @Test
    func testNonNullAnyIsSubtypeOfNullableAny() {
        let ts = TypeSystem()
        #expect(ts.isSubtype(ts.anyType, ts.nullableAnyType))
    }

    @Test
    func testNullabilitySubtype() {
        let ts = TypeSystem()
        let nonNull = ts.make(.primitive(.int, .nonNull))
        let nullable = ts.make(.primitive(.int, .nullable))
        #expect(ts.isSubtype(nonNull, nullable))
        #expect(!(ts.isSubtype(nullable, nonNull)))
    }

    @Test
    func testDifferentPrimitivesNotSubtype() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        #expect(!(ts.isSubtype(intType, stringType)))
    }

    @Test
    func testFunctionSubtypingParamCountMismatch() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let f1 = ts.make(.functionType(FunctionType(params: [intType], returnType: intType)))
        let f2 = ts.make(.functionType(FunctionType(params: [intType, intType], returnType: intType)))
        #expect(!(ts.isSubtype(f1, f2)))
    }

    @Test
    func testFunctionSubtypingSuspendMismatch() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let suspendFn = ts.make(.functionType(FunctionType(params: [], returnType: intType, isSuspend: true)))
        let normalFn = ts.make(.functionType(FunctionType(params: [], returnType: intType, isSuspend: false)))
        #expect(!(ts.isSubtype(suspendFn, normalFn)))
    }

    @Test
    func testFunctionSubtypingReceiverMismatch() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let withReceiver = ts.make(.functionType(FunctionType(receiver: intType, params: [], returnType: intType)))
        let withoutReceiver = ts.make(.functionType(FunctionType(params: [], returnType: intType)))
        #expect(!(ts.isSubtype(withReceiver, withoutReceiver)))
    }

    @Test
    func testFunctionSubtypingContravariantParams() {
        let ts = TypeSystem()
        let anyNonNull = ts.anyType
        let intType = ts.make(.primitive(.int, .nonNull))
        // (Any) -> Int <: (Int) -> Int  -- param contravariance
        let fAny = ts.make(.functionType(FunctionType(params: [anyNonNull], returnType: intType)))
        let fInt = ts.make(.functionType(FunctionType(params: [intType], returnType: intType)))
        #expect(ts.isSubtype(fAny, fInt))
        #expect(!(ts.isSubtype(fInt, fAny)))
    }

    @Test
    func testFunctionSubtypingCovariantReturn() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let anyNonNull = ts.anyType
        // () -> Int <: () -> Any
        let fRetInt = ts.make(.functionType(FunctionType(params: [], returnType: intType)))
        let fRetAny = ts.make(.functionType(FunctionType(params: [], returnType: anyNonNull)))
        #expect(ts.isSubtype(fRetInt, fRetAny))
    }

    @Test
    func testClassSubtypingWithNominalHierarchy() {
        let ts = TypeSystem()
        let parentSymbol = SymbolID(rawValue: 0)
        let childSymbol = SymbolID(rawValue: 1)
        ts.setNominalDirectSupertypes([parentSymbol], for: childSymbol)

        let parentType = ts.make(.classType(ClassType(classSymbol: parentSymbol)))
        let childType = ts.make(.classType(ClassType(classSymbol: childSymbol)))
        #expect(ts.isSubtype(childType, parentType))
        #expect(!(ts.isSubtype(parentType, childType)))
    }

    @Test
    func testNominalSubtypeFallbackAcceptsOnlyStarredOwnAndEnclosingArguments() {
        let types = TypeSystem()
        let parent = SymbolID(rawValue: 80)
        let child = SymbolID(rawValue: 81)
        types.setNominalDirectSupertypes([parent], for: child)
        let source = types.make(.classType(ClassType(classSymbol: child)))
        func target(_ own: [TypeArg], _ enclosing: [TypeArg] = []) -> TypeID {
            types.make(.classType(ClassType(classSymbol: parent, args: own, enclosingTypeArgs: enclosing)))
        }
        #expect(types.isSubtype(source, target([])))
        #expect(types.isSubtype(source, target([.star], [.star])))
        #expect(!types.isSubtype(source, target([.star], [.invariant(types.stringType)])))
        #expect(!types.isSubtype(source, target([.invariant(types.stringType)], [.star])))

        // A matching nonempty lift uses the projected arguments instead of
        // the unresolved-argument fallback.
        types.setNominalSupertypeTypeArgs([.invariant(types.stringType)], for: child, supertype: parent)
        #expect(types.isSubtype(source, target([.invariant(types.stringType)])))
        #expect(!types.isSubtype(source, target([.invariant(types.intType)])))
        #expect(types.isSubtype(source, target([.star], [.star])))
    }

    @Test
    func testKClassNominalFallbackAcceptsEmptyAndStarredArgumentsOnly() {
        let types = TypeSystem()
        let kClass = SymbolID(rawValue: 82)
        let parent = SymbolID(rawValue: 83)
        types.kClassInterfaceSymbol = kClass
        types.setNominalDirectSupertypes([parent], for: kClass)
        let source = types.makeKClassType(argument: types.stringType)
        func target(_ args: [TypeArg]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: parent, args: args)))
        }
        #expect(types.isSubtype(source, target([])))
        #expect(types.isSubtype(source, target([.star])))
        #expect(!types.isSubtype(source, target([.invariant(types.stringType)])))
    }

    @Test
    func testNominalSubtypeClosureInvalidatesOnDirectSupertypeChange() {
        let ts = TypeSystem()
        let grandparentSymbol = SymbolID(rawValue: 100)
        let parentSymbol = SymbolID(rawValue: 101)
        let childSymbol = SymbolID(rawValue: 102)
        let grandchildSymbol = SymbolID(rawValue: 103)
        ts.setNominalDirectSupertypes([grandparentSymbol], for: parentSymbol)
        ts.setNominalDirectSupertypes([parentSymbol], for: childSymbol)
        ts.setNominalDirectSupertypes([childSymbol], for: grandchildSymbol)

        let grandparentType = ts.make(.classType(ClassType(classSymbol: grandparentSymbol)))
        let parentType = ts.make(.classType(ClassType(classSymbol: parentSymbol)))
        let childType = ts.make(.classType(ClassType(classSymbol: childSymbol)))
        let grandchildType = ts.make(.classType(ClassType(classSymbol: grandchildSymbol)))

        #expect(ts.isSubtype(grandchildType, grandparentType))
        #expect(ts.isSubtype(childType, grandparentType))
        #expect(!(ts.isSubtype(grandparentType, grandchildType)))

        ts.setNominalDirectSupertypes([], for: parentSymbol)

        #expect(!(ts.isSubtype(childType, grandparentType)))
        #expect(!(ts.isSubtype(grandchildType, grandparentType)))
        #expect(ts.isSubtype(childType, parentType))
        #expect(ts.isSubtype(grandchildType, parentType))
    }

    @Test
    func testNominalSubtypeClosureInvalidatesOnExpectActualLink() {
        let ts = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        ts.symbolTable = symbols

        let expectName = interner.intern("ExpectBase")
        let actualName = interner.intern("ActualBase")
        let childName = interner.intern("Child")
        let expectSymbol = symbols.define(
            kind: .class,
            name: expectName,
            fqName: [expectName],
            declSite: nil,
            visibility: .public,
            flags: [.expectDeclaration]
        )
        let actualSymbol = symbols.define(
            kind: .class,
            name: actualName,
            fqName: [actualName],
            declSite: nil,
            visibility: .public,
            flags: [.actualDeclaration]
        )
        let childSymbol = symbols.define(
            kind: .class,
            name: childName,
            fqName: [childName],
            declSite: nil,
            visibility: .public
        )
        ts.setNominalDirectSupertypes([expectSymbol], for: childSymbol)

        let childType = ts.make(.classType(ClassType(classSymbol: childSymbol)))
        let expectType = ts.make(.classType(ClassType(classSymbol: expectSymbol)))
        let actualType = ts.make(.classType(ClassType(classSymbol: actualSymbol)))

        #expect(ts.isSubtype(childType, expectType))
        #expect(!(ts.isSubtype(childType, actualType)))

        symbols.setExpectActualLink(expect: expectSymbol, actual: actualSymbol)

        #expect(ts.isSubtype(childType, expectType))
        #expect(ts.isSubtype(childType, actualType))
    }

    @Test
    func testAnnotationSubtyping() {
        let ts = TypeSystem()
        let st = SymbolTable()
        let interner = StringInterner()
        ts.symbolTable = st

        let annoInterfaceSym = st.define(kind: .interface, name: interner.intern("Annotation"), fqName: [interner.intern("kotlin"), interner.intern("Annotation")], declSite: nil, visibility: .public)
        ts.annotationInterfaceSymbol = annoInterfaceSym
        let annotationType = ts.make(.classType(ClassType(classSymbol: annoInterfaceSym)))
        let nullableAnnotationType = ts.make(.classType(ClassType(classSymbol: annoInterfaceSym, args: [], nullability: .nullable)))

        let annoSymbol = st.define(kind: .annotationClass, name: interner.intern("MyAnnotation"), fqName: [interner.intern("MyAnnotation")], declSite: nil, visibility: .public)

        let annoType = ts.make(.classType(ClassType(classSymbol: annoSymbol)))
        let nullableAnnoType = ts.make(.classType(ClassType(classSymbol: annoSymbol, args: [], nullability: .nullable)))

        // Annotation class <: Annotation
        #expect(ts.isSubtype(annoType, annotationType))
        #expect(ts.isSubtype(nullableAnnoType, nullableAnnotationType))

        // Annotation <: Any
        #expect(ts.isSubtype(annotationType, ts.anyType))

        // Normal class is NOT <: Annotation
        let classSymbol = st.define(kind: .class, name: interner.intern("MyClass"), fqName: [interner.intern("MyClass")], declSite: nil, visibility: .public)
        let classType = ts.make(.classType(ClassType(classSymbol: classSymbol)))
        #expect(!(ts.isSubtype(classType, annotationType)))
        #expect(!(ts.isSubtype(nullableAnnotationType, annotationType)))
        #expect(!(ts.isSubtype(nullableAnnoType, annotationType)))

        // Nothing <: Annotation
        #expect(ts.isSubtype(ts.nothingType, annotationType))
    }

    @Test
    func testIntersectionSubtypingAllPartsSubtype() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let intersect = ts.make(.intersection([intType]))
        #expect(ts.isSubtype(intersect, ts.anyType))
    }

    @Test
    func testSubtypeOfIntersectionContainsMatch() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let intersect = ts.make(.intersection([intType, ts.anyType]))
        #expect(ts.isSubtype(intType, intersect))
    }

    // MARK: - LUB / GLB

    @Test
    func testLubRetainsCommonDeclaredAndCapturedUpperBounds() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        func parameter(_ text: String) -> SymbolID {
            let name = interner.intern(text)
            return symbols.define(kind: .typeParameter, name: name, fqName: [name],
                                  declSite: nil, visibility: .public)
        }

        let a = parameter("A"), b = parameter("B")
        symbols.setTypeParameterUpperBounds([types.anyType, types.stringType], for: a)
        symbols.setTypeParameterUpperBounds([types.stringType, types.anyType], for: b)
        let aType = types.make(.typeParam(TypeParamType(symbol: a)))
        let bType = types.make(.typeParam(TypeParamType(symbol: b)))
        let declared = [aType, bType, aType]
        #expect(types.lub(declared) == types.stringType)
        #expect(types.inferenceLubRetainingSharedSupertypes(declared) == types.stringType)
        #expect(!types.canHoldNull(aType))
        #expect(!types.canHoldNull(bType))

        let c = parameter("C"), d = parameter("D")
        // A capture contributes its own upper bound, not the declared Any?.
        symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: c)
        symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: d)
        let cType = types.make(.typeParam(TypeParamType(
            symbol: c, capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: types.stringType)
        )))
        let dType = types.make(.typeParam(TypeParamType(
            symbol: d, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.stringType)
        )))
        let captured = [cType, dType, cType]
        #expect(types.lub(captured) == types.stringType)
        #expect(types.inferenceLubRetainingSharedSupertypes(captured) == types.stringType)
        #expect(!types.canHoldNull(cType))
        #expect(!types.canHoldNull(dType))
    }

    @Test
    func testLubOfEmptyReturnsError() {
        let ts = TypeSystem()
        #expect(ts.lub([]) == ts.errorType)
    }

    @Test
    func testLubOfSingleTypeReturnsThatType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.lub([intType]) == intType)
    }

    @Test
    func testLubOfIdenticalTypesReturnsThatType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.lub([intType, intType, intType]) == intType)
    }

    @Test
    func testLubOfMixedTypesReturnsAny() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        #expect(ts.lub([intType, stringType]) == ts.anyType)
    }

    @Test
    func testLubCombinesCovariantNominalArgumentsUsingTheirCommonSupertype() {
        let ts = TypeSystem()
        let pairSymbol = SymbolID(rawValue: 100)
        let moduleSymbol = SymbolID(rawValue: 101)
        let aSymbol = SymbolID(rawValue: 102)
        let bSymbol = SymbolID(rawValue: 103)
        let unrelatedSymbol = SymbolID(rawValue: 104)
        ts.setNominalTypeParameterVariances([.out, .out], for: pairSymbol)
        ts.setNominalDirectSupertypes([moduleSymbol], for: aSymbol)
        ts.setNominalDirectSupertypes([moduleSymbol], for: bSymbol)

        func nominalType(_ symbol: SymbolID) -> TypeID {
            ts.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }

        let moduleType = nominalType(moduleSymbol)
        let aType = nominalType(aSymbol)
        let bType = nominalType(bSymbol)
        let unrelatedType = nominalType(unrelatedSymbol)
        let pairA = ts.make(.classType(ClassType(
            classSymbol: pairSymbol,
            args: [.invariant(ts.stringType), .invariant(aType)],
            nullability: .nonNull
        )))
        let pairB = ts.make(.classType(ClassType(
            classSymbol: pairSymbol,
            args: [.invariant(ts.stringType), .invariant(bType)],
            nullability: .nonNull
        )))

        #expect(ts.lub([aType, bType]) == moduleType)
        #expect(ts.lub([aType, unrelatedType]) == ts.anyType)

        let pairLub = ts.lub([pairA, pairB])
        guard case let .classType(pairType) = ts.kind(of: pairLub) else {
            Issue.record("Expected a Pair type for the LUB, got \(ts.renderType(pairLub))")
            return
        }
        #expect(pairType.classSymbol == pairSymbol)
        #expect(pairType.args == [.invariant(ts.stringType), .out(moduleType)])
        #expect(ts.isSubtype(pairA, pairLub))
        #expect(ts.isSubtype(pairB, pairLub))
    }

    @Test
    func testLubInputStagingPreservesBottomPrecedenceAndInvalidIDs() {
        let types = TypeSystem()
        let unknown = TypeID(rawValue: Int32.max)
        let nullableInt = types.makeNullable(types.intType)
        let platformNothing = types.make(.nothing(.platformType))
        #expect(platformNothing == types.nullableNothingType)
        let cases: [([TypeID], TypeID)] = [
            ([], types.errorType),
            ([types.errorType, TypeID.invalid, unknown], types.errorType),
            ([types.errorType, types.nothingType, unknown], types.nothingType),
            ([types.nothingType, types.nullableNothingType, types.errorType], types.nullableNothingType),
            ([platformNothing, types.nothingType, unknown], types.nullableNothingType),
            ([types.intType, types.nothingType, unknown, types.errorType, types.intType], types.intType),
            ([types.intType, types.nothingType, unknown, types.nullableNothingType], nullableInt),
            ([types.errorType, nullableInt, types.nothingType, unknown], nullableInt),
        ]
        for (inputs, expected) in cases {
            #expect(types.lub(inputs) == expected)
            #expect(types.lub(Array(inputs.reversed())) == expected)
            #expect(types.inferenceLubRetainingSharedSupertypes(inputs) == expected)
            #expect(types.inferenceLubRetainingSharedSupertypes(Array(inputs.reversed())) == expected)
        }
    }

    @Test
    func testLubFiltersNothingAndError() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.lub([intType, ts.nothingType]) == intType)
        #expect(ts.lub([intType, ts.errorType]) == intType)
    }

    @Test
    func testLubOfOnlyNothingReturnsNothing() {
        let ts = TypeSystem()
        #expect(ts.lub([ts.nothingType]) == ts.nothingType)
    }

    @Test
    func testLubOfNullableTypesReturnsNullableAny() {
        let ts = TypeSystem()
        let nullableInt = ts.make(.primitive(.int, .nullable))
        let nullableString = ts.makeNullable(ts.stringType)
        #expect(ts.lub([nullableInt, nullableString]) == ts.nullableAnyType)
    }

    // MARK: - lub() nearest-common-supertype fallback (residual of #6456)

    @Test
    func testLubOfNumericPrimitivesReturnsNumber() {
        let ts = TypeSystem()
        let numberSymbol = SymbolID(rawValue: 100)
        ts.numberClassSymbol = numberSymbol
        let intType = ts.make(.primitive(.int, .nonNull))
        let longType = ts.make(.primitive(.long, .nonNull))
        // Neither Int nor Long is a subtype of the other, so their only
        // common ancestor besides Any is kotlin.Number. Regression for
        // KSWIFTK-TYPE-0001 on `val n: Number = pick(1, 2L)` (T's lower
        // bounds [Int, Long] used to widen straight to Any).
        let result = ts.lub([intType, longType])
        if case let .classType(ct) = ts.kind(of: result) {
            #expect(ct.classSymbol == numberSymbol)
            #expect(ct.nullability == .nonNull)
        } else {
            Issue.record("Expected classType(Number) for lub of Int and Long, got \(ts.renderType(result))")
        }
    }

    @Test
    func testLubOfNumericPrimitivesWithNullableNothingReturnsNullableNumber() {
        let ts = TypeSystem()
        let numberSymbol = SymbolID(rawValue: 100)
        ts.numberClassSymbol = numberSymbol
        let intType = ts.make(.primitive(.int, .nonNull))
        let longType = ts.make(.primitive(.long, .nonNull))
        let result = ts.lub([intType, longType, ts.nullableNothingType])
        if case let .classType(ct) = ts.kind(of: result) {
            #expect(ct.classSymbol == numberSymbol)
            #expect(ct.nullability == .nullable)
        } else {
            Issue.record("Expected classType(Number?) for lub of Int, Long and Nothing?, got \(ts.renderType(result))")
        }
    }

    @Test
    func testLubOfDominatingBoundReturnsThatBoundEvenWhenNotFirst() {
        let ts = TypeSystem()
        let numberSymbol = SymbolID(rawValue: 100)
        ts.numberClassSymbol = numberSymbol
        let intType = ts.make(.primitive(.int, .nonNull))
        let longType = ts.make(.primitive(.long, .nonNull))
        let numberType = ts.make(.classType(ClassType(classSymbol: numberSymbol, args: [], nullability: .nonNull)))
        // Number already dominates Int and Long even though it isn't the
        // first element; unlike the narrower pre-existing `.typeParam`-only
        // check, this must not depend on input order.
        #expect(ts.lub([intType, longType, numberType]) == numberType)
        #expect(ts.lub([intType, numberType, longType]) == numberType)
    }

    @Test
    func testLubOfNumericPrimitivesWithoutNumberSymbolFallsBackToAny() {
        let ts = TypeSystem()
        // numberClassSymbol left nil, e.g. a phase before header
        // registration has run: must not crash and must keep the old,
        // safe (if imprecise) Any fallback.
        let intType = ts.make(.primitive(.int, .nonNull))
        let longType = ts.make(.primitive(.long, .nonNull))
        #expect(ts.lub([intType, longType]) == ts.anyType)
    }

    @Test
    func testGlbOfEmptyReturnsError() {
        let ts = TypeSystem()
        #expect(ts.glb([]) == ts.errorType)
    }

    @Test
    func testGlbOfIdenticalReturnsType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.glb([intType, intType]) == intType)
    }

    @Test
    func testGlbContainingNothingReturnsNothing() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        #expect(ts.glb([intType, ts.nothingType]) == ts.nothingType)
    }

    @Test
    func testGlbOfDifferentTypesReturnsIntersection() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        let result = ts.glb([intType, stringType])
        if case let .intersection(parts) = ts.kind(of: result) {
            #expect(parts.count == 2)
        } else {
            Issue.record("Expected intersection type from glb")
        }
    }

    // MARK: - Nominal Supertypes

    @Test
    func testSetAndGetNominalDirectSupertypes() {
        let ts = TypeSystem()
        let sym = SymbolID(rawValue: 0)
        let parent = SymbolID(rawValue: 1)
        ts.setNominalDirectSupertypes([parent], for: sym)
        #expect(ts.directNominalSupertypes(for: sym) == [parent])
    }

    @Test
    func testDirectNominalSupertypesReturnsEmptyForUnknown() {
        let ts = TypeSystem()
        #expect(ts.directNominalSupertypes(for: SymbolID(rawValue: 99)) == [])
    }

    @Test
    func testSetNominalDirectSupertypesDeduplicates() {
        let ts = TypeSystem()
        let sym = SymbolID(rawValue: 0)
        let parent = SymbolID(rawValue: 1)
        ts.setNominalDirectSupertypes([parent, parent, parent], for: sym)
        #expect(ts.directNominalSupertypes(for: sym).count == 1)
    }

    // MARK: - Type Parameter Variances

    @Test
    func testSetAndGetTypeParameterVariances() {
        let ts = TypeSystem()
        let sym = SymbolID(rawValue: 0)
        ts.setNominalTypeParameterVariances([.out, .in, .invariant], for: sym)
        #expect(ts.nominalTypeParameterVariances(for: sym) == [.out, .in, .invariant])
    }

    @Test
    func testTypeParameterVariancesReturnsEmptyForUnknown() {
        let ts = TypeSystem()
        #expect(ts.nominalTypeParameterVariances(for: SymbolID(rawValue: 42)) == [])
    }

    // MARK: - Platform Type (T!)

    @Test
    func testPlatformTypeMakeAndKind() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        #expect(ts.kind(of: platformInt) == .primitive(.int, .platformType))
    }

    @Test
    func testPlatformTypeNullabilityOf() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        #expect(ts.nullability(of: platformInt) == .platformType)
    }

    @Test
    func testPlatformTypeIsSubtypeOfNonNull() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        let nonNullInt = ts.make(.primitive(.int, .nonNull))
        #expect(ts.isSubtype(platformInt, nonNullInt))
    }

    @Test
    func testPlatformTypeIsSubtypeOfNullable() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        let nullableInt = ts.make(.primitive(.int, .nullable))
        #expect(ts.isSubtype(platformInt, nullableInt))
    }

    @Test
    func testNonNullIsSubtypeOfPlatformType() {
        let ts = TypeSystem()
        let nonNullInt = ts.make(.primitive(.int, .nonNull))
        let platformInt = ts.make(.primitive(.int, .platformType))
        #expect(ts.isSubtype(nonNullInt, platformInt))
    }

    @Test
    func testNullableIsSubtypeOfPlatformType() {
        let ts = TypeSystem()
        let nullableInt = ts.make(.primitive(.int, .nullable))
        let platformInt = ts.make(.primitive(.int, .platformType))
        #expect(ts.isSubtype(nullableInt, platformInt))
    }

    @Test
    func testPlatformTypeIsNotDefinitelyNonNull() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        #expect(!(ts.isDefinitelyNonNull(platformInt)))
    }

    @Test
    func testWithNullabilityPlatformType() {
        let ts = TypeSystem()
        let platformAny = ts.withNullability(.platformType, for: ts.anyType)
        #expect(ts.nullability(of: platformAny) == .platformType)
    }

    @Test
    func testMakeNullableOnPlatformType() {
        let ts = TypeSystem()
        let platformInt = ts.make(.primitive(.int, .platformType))
        let nullableInt = ts.makeNullable(platformInt)
        #expect(ts.nullability(of: nullableInt) == .nullable)
    }

    @Test
    func testWithNullabilityPlatformTypeForNothingNormalizesToNullableNothing() {
        let types = TypeSystem()
        let normalized = types.withNullability(.platformType, for: types.nothingType)
        #expect(normalized == types.nullableNothingType)
        #expect(types.kind(of: normalized) == .nothing(.nullable))
    }

    @Test
    func testMakeNothingPlatformTypeNormalizesToNullableNothing() {
        let types = TypeSystem()
        let normalized = types.make(.nothing(.platformType))
        #expect(normalized == types.nullableNothingType)
        #expect(types.kind(of: normalized) == .nothing(.nullable))
    }

    @Test
    func testNothingNullableIsSubtypeOfPlatformType() {
        let types = TypeSystem()
        let platformInt = types.make(.primitive(.int, .platformType))
        let platformAny = types.withNullability(.platformType, for: types.anyType)
        #expect(types.isSubtype(types.nullableNothingType, platformInt))
        #expect(types.isSubtype(types.nullableNothingType, platformAny))
    }

    // MARK: - KClass<T> (REFL-001)

    @Test
    func testMakeKClassType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType)
        if case let .kClassType(kc) = ts.kind(of: kClassInt) {
            #expect(kc.argument == intType)
            #expect(kc.nullability == .nonNull)
        } else {
            Issue.record("Expected kClassType")
        }
    }

    @Test
    func testMakeKClassTypeDeduplicates() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let a = ts.makeKClassType(argument: intType)
        let b = ts.makeKClassType(argument: intType)
        #expect(a == b)
    }

    @Test
    func testMakeKClassTypeDistinctArguments() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        let kClassInt = ts.makeKClassType(argument: intType)
        let kClassString = ts.makeKClassType(argument: stringType)
        #expect(kClassInt != kClassString)
    }

    @Test
    func testKClassTypeNullability() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nonNull = ts.makeKClassType(argument: intType, nullability: .nonNull)
        let nullable = ts.makeKClassType(argument: intType, nullability: .nullable)
        #expect(ts.isDefinitelyNonNull(nonNull))
        #expect(!(ts.isDefinitelyNonNull(nullable)))
        #expect(ts.nullability(of: nonNull) == .nonNull)
        #expect(ts.nullability(of: nullable) == .nullable)
    }

    @Test
    func testKClassTypeWithNullability() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nonNull = ts.makeKClassType(argument: intType)
        let nullable = ts.makeNullable(nonNull)
        #expect(nonNull != nullable)
        #expect(ts.nullability(of: nullable) == .nullable)
        // Round-trip back to non-null
        let backToNonNull = ts.makeNonNullable(nullable)
        #expect(backToNonNull == nonNull)
    }

    @Test
    func testKClassSubtypingSameArgument() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassA = ts.makeKClassType(argument: intType)
        let kClassB = ts.makeKClassType(argument: intType)
        #expect(ts.isSubtype(kClassA, kClassB))
    }

    @Test
    func testKClassSubtypingDifferentArguments() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        let kClassInt = ts.makeKClassType(argument: intType)
        let kClassString = ts.makeKClassType(argument: stringType)
        // Unrelated invariant arguments are not compatible.
        #expect(!(ts.isSubtype(kClassInt, kClassString)))
    }

    @Test
    func testKClassSubtypingIsInvariant() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType)
        let kClassAny = ts.makeKClassType(argument: ts.anyType)
        #expect(!(ts.isSubtype(kClassInt, kClassAny)))
        #expect(!(ts.isSubtype(kClassAny, kClassInt)))
    }

    @Test
    func testKClassIsSubtypeOfAny() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType)
        #expect(ts.isSubtype(kClassInt, ts.anyType))
        #expect(ts.isSubtype(kClassInt, ts.nullableAnyType))
    }

    @Test
    func testKClassNullableSubtyping() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nonNull = ts.makeKClassType(argument: intType, nullability: .nonNull)
        let nullable = ts.makeKClassType(argument: intType, nullability: .nullable)
        // KClass<Int> <: KClass<Int>?
        #expect(ts.isSubtype(nonNull, nullable))
        // KClass<Int>? is NOT <: KClass<Int>
        #expect(!(ts.isSubtype(nullable, nonNull)))
    }

    @Test
    func testNothingNullableIsSubtypeOfNullableKClass() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nullableKClass = ts.makeKClassType(argument: intType, nullability: .nullable)
        #expect(ts.isSubtype(ts.nullableNothingType, nullableKClass))
    }

    @Test
    func testNothingNullableIsNotSubtypeOfNonNullKClass() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let nonNullKClass = ts.makeKClassType(argument: intType, nullability: .nonNull)
        #expect(!(ts.isSubtype(ts.nullableNothingType, nonNullKClass)))
    }

    @Test
    func testKClassTypeContainsTypeParam() {
        let ts = TypeSystem()
        let tpSymbol = SymbolID(rawValue: 42)
        let tpType = ts.make(.typeParam(TypeParamType(symbol: tpSymbol)))
        let kClassT = ts.makeKClassType(argument: tpType)
        #expect(ts.typeContainsTypeParam(kClassT, symbol: tpSymbol))
        #expect(!(ts.typeContainsTypeParam(kClassT, symbol: SymbolID(rawValue: 99))))
    }

    @Test
    func testRenderKClassType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType)
        #expect(ts.renderType(kClassInt) == "KClass<Int>")
    }

    @Test
    func testRenderNullableKClassType() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType, nullability: .nullable)
        #expect(ts.renderType(kClassInt) == "KClass<Int>?")
    }

    @Test
    func testSubstituteKClassTypeArgument() {
        let ts = TypeSystem()
        let tpSymbol = SymbolID(rawValue: 10)
        let tpType = ts.make(.typeParam(TypeParamType(symbol: tpSymbol)))
        let kClassT = ts.makeKClassType(argument: tpType)
        let intType = ts.make(.primitive(.int, .nonNull))

        let typeVarBySymbol = ts.makeTypeVarBySymbol([tpSymbol])
        let substitution: [TypeVarID: TypeID] = [TypeVarID(rawValue: 0): intType]

        let result = ts.substituteTypeParameters(
            in: kClassT,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
        // After substitution, should be KClass<Int>
        if case let .kClassType(kc) = ts.kind(of: result) {
            #expect(kc.argument == intType)
            #expect(kc.nullability == .nonNull)
        } else {
            Issue.record("Expected kClassType after substitution, got \(ts.kind(of: result))")
        }
    }

    @Test
    func testProjectionSubstitutionAndRenderingPreserveVarianceAndStar() {
        let types = TypeSystem()
        let child = SymbolID(rawValue: 40)
        let parent = SymbolID(rawValue: 41)
        let parameter = SymbolID(rawValue: 42)
        let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let template: [TypeArg] = [.invariant(parameterType), .out(parameterType), .in(parameterType), .star]
        let expected: [TypeArg] = [.invariant(types.stringType), .out(types.stringType), .in(types.stringType), .star]

        let original = types.make(.classType(ClassType(classSymbol: parent, args: template)))
        let substituted = types.substituteTypeParameters(
            in: original, substitution: [TypeVarID(rawValue: 0): types.stringType],
            typeVarBySymbol: types.makeTypeVarBySymbol([parameter])
        )
        #expect(substituted == types.make(.classType(ClassType(classSymbol: parent, args: expected))))
        #expect(types.renderType(substituted) == "Class#41<String, out String, in String, *>")

        types.setNominalTypeParameterSymbols([parameter], for: child)
        types.setNominalDirectSupertypes([parent], for: child)
        types.setNominalSupertypeTypeArgs(template, for: child, supertype: parent)
        #expect(types.liftedNominalSupertypeArgs(
            from: child, childArgs: [.invariant(types.stringType)], to: parent
        ) == expected)

        // Direct synthetic fixture for the constraint renderer's projection
        // formatting: the production Comparable identity check is unchanged.
        types.comparableInterfaceSymbol = parent
        #expect(types.renderConstraintType(substituted) == "Comparable<String, out String, in String, *>")
    }

    // MARK: - REFL-001: KClass LUB tests

    @Test
    func testLubKClassSameArgument() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt1 = ts.makeKClassType(argument: intType)
        let kClassInt2 = ts.makeKClassType(argument: intType)
        // lub(KClass<Int>, KClass<Int>) == KClass<Int>
        let result = ts.lub([kClassInt1, kClassInt2])
        #expect(result == kClassInt1)
    }

    @Test
    func testLubKClassDifferentArguments() {
        let ts = TypeSystem()
        ts.kClassInterfaceSymbol = SymbolID(rawValue: 42)
        let intType = ts.make(.primitive(.int, .nonNull))
        let stringType = ts.stringType
        let kClassInt = ts.makeKClassType(argument: intType)
        let kClassString = ts.makeKClassType(argument: stringType)
        // A join must retain an out projection instead of inventing KClass<Any>.
        let result = ts.lub([kClassInt, kClassString])
        if case let .classType(kc) = ts.kind(of: result),
           case let .out(argument) = kc.args.first {
            #expect(kc.nullability == .nonNull)
            // The inner argument should be a supertype of both Int and String
            #expect(
                ts.isSubtype(intType, argument) && ts.isSubtype(stringType, argument),
                "KClass argument should be a supertype of both Int and String"
            )
        } else {
            Issue.record("Expected projected KClass for lub, got \(ts.renderType(result))")
        }
        #expect(ts.isSubtype(kClassInt, result))
        #expect(ts.isSubtype(kClassString, result))
        #expect(!ts.isSubtype(result, ts.makeKClassType(argument: ts.anyType)))
    }

    @Test
    func testLubKClassNullablePreserved() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassNonNull = ts.makeKClassType(argument: intType, nullability: .nonNull)
        let kClassNullable = ts.makeKClassType(argument: intType, nullability: .nullable)
        // lub(KClass<Int>, KClass<Int>?) == KClass<Int>?
        let result = ts.lub([kClassNonNull, kClassNullable])
        if case let .kClassType(kc) = ts.kind(of: result) {
            #expect(kc.argument == intType)
            #expect(kc.nullability == .nullable, "LUB of non-null and nullable KClass should be nullable")
        } else {
            Issue.record("Expected kClassType for lub, got \(ts.renderType(result))")
        }
    }

    @Test
    func testLubKClassAndNonKClassFallsToAny() {
        let ts = TypeSystem()
        let intType = ts.make(.primitive(.int, .nonNull))
        let kClassInt = ts.makeKClassType(argument: intType)
        // lub(KClass<Int>, Int) should fall back to Any? (not KClass)
        let result = ts.lub([kClassInt, intType])
        #expect(
            !({ if case .kClassType = ts.kind(of: result) { return true }; return false }()),
            "LUB of KClass and non-KClass should not be a KClass type"
        )
    }
}
