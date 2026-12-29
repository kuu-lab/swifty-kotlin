@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct TypeCheckDelegateCoverageTests {
    @Test func joinMemberFlowKeepsOnlyFactsPresentInEveryReachingBranch() {
        let fixture = makeTypeCheckFixture()
        let checker = fixture.driver.controlFlowChecker
        let kept = DataFlowReference(root: SymbolID(rawValue: 10), properties: [SymbolID(rawValue: 11)])
        let missingLater = DataFlowReference(root: SymbolID(rawValue: 10), properties: [SymbolID(rawValue: 12)])
        let onlyLater = DataFlowReference(root: SymbolID(rawValue: 10), properties: [SymbolID(rawValue: 13)])
        let stablePlatform = VariableFlowState(
            possibleTypes: [fixture.types.intType], nullability: .platformType, isStable: true,
            valueFacts: DataFlowValueFacts(possibleValues: [.boolean(true)])
        )
        let unstableNullable = VariableFlowState(
            possibleTypes: [fixture.types.stringType], nullability: .nullable, isStable: false
        )
        var first: LocalBindings = [:]
        first.memberFlow = [kept: stablePlatform, missingLater: stablePlatform]
        var second: LocalBindings = [:]
        second.memberFlow = [kept: unstableNullable, missingLater: unstableNullable, onlyLater: unstableNullable]
        var third: LocalBindings = [:]
        third.memberFlow = [kept: stablePlatform, onlyLater: stablePlatform]
        let base = [onlyLater: stablePlatform]
        #expect(checker.joinMemberFlow(from: [], base: base) == base)
        #expect(checker.joinMemberFlow(from: [first], base: base) == first.memberFlow)
        #expect(checker.joinMemberFlow(from: [first, second, third], base: base) == [
            kept: VariableFlowState(
                possibleTypes: [fixture.types.intType, fixture.types.stringType],
                nullability: .nullable, isStable: false
            ),
        ])
        #expect(checker.joinMemberFlow(from: [first, first], base: base)[kept] == VariableFlowState(
            possibleTypes: [fixture.types.intType], nullability: .nonNull, isStable: true
        ))
    }

    @Test func receiverCopyingKeepsExplicitNilAndGenericEnclosingLookup() throws {
        let fixture = makeTypeCheckFixture()
        let base = fixture.makeInferenceContext()
        let markerName = fixture.interner.intern("Marker")
        let marker = fixture.symbols.define(
            kind: .annotationClass, name: markerName,
            fqName: [fixture.interner.intern("sample"), markerName], declSite: nil, visibility: .public
        )
        fixture.symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.DslMarker")], for: marker)
        base.scope.insert(marker)
        let ownerName = fixture.interner.intern("GenericOwner")
        let owner = fixture.symbols.define(
            kind: .class, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .public
        )
        let parameterName = fixture.interner.intern("T")
        let parameter = fixture.symbols.define(
            kind: .typeParameter, name: parameterName, fqName: [ownerName, parameterName],
            declSite: nil, visibility: .private
        )
        fixture.types.setNominalTypeParameterSymbols([parameter], for: owner)
        fixture.symbols.setAnnotations([
            MetadataAnnotationRecord(annotationFQName: "sample.Marker"),
            MetadataAnnotationRecord(annotationFQName: "Marker"),
        ], for: owner)
        let genericReceiver = fixture.types.make(.classType(ClassType(
            classSymbol: owner,
            args: [.invariant(fixture.types.make(.typeParam(TypeParamType(symbol: parameter))))],
            nullability: .nonNull
        )))
        let withOwner = base.copying(enclosingClassSymbol: .some(owner))
        #expect(withOwner.implicitReceiverMemberLookupTypes() == [genericReceiver])
        let entries = withOwner.implicitReceiverMemberLookupEntries()
        #expect(entries.map { $0.type } == [genericReceiver])
        #expect(entries.first?.symbol == owner)
        #expect(withOwner.excludingEnclosingClassReceiver().implicitReceiverMemberLookupTypes().isEmpty)
        #expect(withOwner.excludingEnclosingClassReceiver().implicitReceiverMemberLookupEntries().isEmpty)

        let markers: Set<String> = ["sample.Marker", "Marker"]
        let withReceiver = base.with(implicitReceiverType: genericReceiver)
        #expect(withReceiver.implicitReceiverType == genericReceiver)
        #expect(withReceiver.activeDslMarkerAnnotations == markers)
        #expect(withReceiver.copying().implicitReceiverType == genericReceiver)
        #expect(withReceiver.copying().activeDslMarkerAnnotations == markers)
        let cleared = withReceiver.with(implicitReceiverType: nil)
        #expect(cleared.implicitReceiverType == nil)
        #expect(cleared.activeDslMarkerAnnotations.isEmpty)
        #expect(withReceiver.copying(implicitReceiverType: .some(nil)).activeDslMarkerAnnotations.isEmpty)
        #expect(withReceiver.activeDslMarkerAnnotations == markers)
        #expect(base.implicitReceiverType == nil)
        #expect(base.activeDslMarkerAnnotations.isEmpty)
    }

    @Test func rangeClassificationsUseTheDeclaredElementType() {
        let fixture = makeTypeCheckFixture()
        let helpers = TypeCheckHelpers()

        func nominalType(_ name: String, args: [TypeArg] = [], root: String = "kotlin") -> TypeID {
            let interned = fixture.interner.intern(name)
            let symbol = fixture.symbols.define(
                kind: .class, name: interned,
                fqName: [fixture.interner.intern(root), fixture.interner.intern("ranges"), interned],
                declSite: nil, visibility: .public
            )
            return fixture.types.make(.classType(ClassType(classSymbol: symbol, args: args, nullability: .nonNull)))
        }

        let discreteTypes: [(String, TypeID)] = [
            ("Int", fixture.types.intType), ("Long", fixture.types.longType),
            ("UInt", fixture.types.uintType), ("ULong", fixture.types.ulongType),
            ("Char", fixture.types.charType),
        ]
        for (prefix, element) in discreteTypes {
            for suffix in ["Range", "Progression"] {
                let type = nominalType(prefix + suffix)
                #expect(nominalRangeElementType(for: type, sema: fixture.sema, interner: fixture.interner) == element)
                #expect(helpers.isRangeLikeType(type, sema: fixture.sema, interner: fixture.interner))
                #expect(!helpers.isRangeInterfaceType(type, sema: fixture.sema, interner: fixture.interner))
                #expect(helpers.rangeLikeDeclaredElementType(for: type, sema: fixture.sema, interner: fixture.interner) == element)
            }
        }
        for name in ["ClosedRange", "OpenEndRange", "ClosedFloatingPointRange"] {
            let type = nominalType(name, args: [.invariant(fixture.types.doubleType)])
            #expect(nominalRangeElementType(for: type, sema: fixture.sema, interner: fixture.interner) == nil)
            #expect(helpers.isRangeLikeType(type, sema: fixture.sema, interner: fixture.interner))
            #expect(helpers.isRangeInterfaceType(type, sema: fixture.sema, interner: fixture.interner))
            #expect(helpers.rangeLikeDeclaredElementType(for: type, sema: fixture.sema, interner: fixture.interner) == fixture.types.doubleType)
            if case let .classType(classType) = fixture.types.kind(of: type) {
                let starred = fixture.types.make(.classType(ClassType(classSymbol: classType.classSymbol, args: [.star])))
                #expect(helpers.isRangeLikeType(starred, sema: fixture.sema, interner: fixture.interner))
                #expect(helpers.isRangeInterfaceType(starred, sema: fixture.sema, interner: fixture.interner))
                #expect(helpers.rangeLikeDeclaredElementType(for: starred, sema: fixture.sema, interner: fixture.interner) == nil)
            } else {
                Issue.record("Expected a nominal range interface type")
            }
        }
        for element in [fixture.types.intType, fixture.types.longType, fixture.types.uintType, fixture.types.ulongType] {
            #expect(helpers.iterableElementType(for: element, isRangeExpr: true, sema: fixture.sema, interner: fixture.interner) == element)
        }
        #expect(helpers.iterableElementType(for: fixture.types.intType, isRangeExpr: true, isCharRangeExpr: true, sema: fixture.sema, interner: fixture.interner) == fixture.types.charType)
        let foreign = nominalType("IntRange", root: "user")
        #expect(!helpers.isRangeLikeType(foreign, sema: fixture.sema, interner: fixture.interner))
        #expect(!helpers.isRangeInterfaceType(foreign, sema: fixture.sema, interner: fixture.interner))
        let other = nominalType("CustomRange")
        #expect(!helpers.isRangeLikeType(other, sema: fixture.sema, interner: fixture.interner))
        #expect(!helpers.isRangeInterfaceType(other, sema: fixture.sema, interner: fixture.interner))
        #expect(helpers.rangeLikeDeclaredElementType(for: other, sema: fixture.sema, interner: fixture.interner) == nil)
    }

    @Test
    func resolvedCollectionElementTypeDoesNotDependOnReceiverSyntax() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let types = fixture.types
        let range = makeRange()
        let name = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("receiver"), range))
        let call = fixture.astArena.appendExpr(.call(callee: name, typeArgs: [], args: [], range: range))
        let absent = ExprID(rawValue: .max)

        let fqName = ["kotlin", "collections", "List"].map(fixture.interner.intern)
        let list = fixture.symbols.define(
            kind: .interface, name: fqName[2], fqName: fqName,
            declSite: nil, visibility: .public
        )
        let concrete = types.make(.classType(ClassType(
            classSymbol: list, args: [.out(types.stringType)]
        )))
        let star = types.make(.classType(ClassType(classSymbol: list, args: [.star])))
        let cases: [(TypeID, TypeID)] = [
            (concrete, types.stringType),
            (types.makeNullable(concrete), types.stringType),
            (star, types.anyType),
            (types.intType, types.anyType),
        ]
        for receiver in [name, call, absent] {
            for (type, expected) in cases {
                #expect(fixture.driver.callChecker.resolvedCollectionElementType(
                    receiverID: receiver, receiverType: type, sema: fixture.sema,
                    interner: fixture.interner, ctx: ctx
                ) == expected)
            }
        }
    }

    @Test
    func testInferIndexedCompoundAssignResolvesOperatorGetPath() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let boxClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Box"),
            fqName: [fixture.interner.intern("Box")],
            declSite: nil,
            visibility: .public
        )
        let boxType = fixture.types.make(.classType(ClassType(classSymbol: boxClass, args: [], nullability: .nonNull)))

        let getSymbol = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("get"),
            fqName: [fixture.interner.intern("Box"), fixture.interner.intern("get")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(boxClass, for: getSymbol)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: boxType,
                parameterTypes: [fixture.types.intType],
                returnType: fixture.types.intType,
                valueParameterSymbols: [SymbolID(rawValue: 100)]
            ),
            for: getSymbol
        )

        // A matching set() must also resolve: real Kotlin requires both
        // halves for `box[i] += v`, and inferIndexedCompoundAssignExpr now
        // rejects a get()-only receiver (see
        // testInferIndexedCompoundAssignMissingSetOperatorEmitsDiagnostic)
        // instead of silently falling back to the raw array runtime.
        let setSymbol = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("set"),
            fqName: [fixture.interner.intern("Box"), fixture.interner.intern("set")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(boxClass, for: setSymbol)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: boxType,
                parameterTypes: [fixture.types.intType, fixture.types.intType],
                returnType: fixture.types.unitType,
                valueParameterSymbols: [SymbolID(rawValue: 101), SymbolID(rawValue: 102)]
            ),
            for: setSymbol
        )

        let boxLocalSymbol = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("box"),
            fqName: [fixture.interner.intern("box")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("box")] = (boxType, boxLocalSymbol, false, true)

        let receiverExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("box"), range))
        let indexExpr = fixture.astArena.appendExpr(.intLiteral(0, range))
        let valueExpr = fixture.astArena.appendExpr(.intLiteral(1, range))
        let targetExpr = fixture.astArena.appendExpr(
            .indexedCompoundAssign(
                op: .plusAssign,
                receiver: receiverExpr,
                indices: [indexExpr],
                value: valueExpr,
                range: range
            )
        )

        let inferred = fixture.driver.localDeclChecker.inferIndexedCompoundAssignExpr(
            targetExpr,
            op: .plusAssign,
            receiverExpr: receiverExpr,
            indices: [indexExpr],
            valueExpr: valueExpr,
            range: range,
            ctx: ctx,
            locals: &locals
        )

        #expect(inferred == fixture.types.unitType)
        #expect(fixture.bindings.exprType(for: targetExpr) == fixture.types.unitType)
        #expect(fixture.bindings.callBinding(for: targetExpr)?.chosenCallee == getSymbol)
        #expect(fixture.bindings.indexedCompoundAssignOperatorBinding(for: targetExpr)?.setCall.chosenCallee == setSymbol)
    }

    // KSWIFTK-BUG: a receiver whose get() resolves but has no matching set()
    // overload (missing entirely, wrong arity, mismatched parameter types...)
    // must be rejected at Sema, matching real Kotlin's "no set method
    // providing array access" error. Before this diagnostic, Sema silently
    // left the expr bound to unitType with no IndexedCompoundAssignOperator-
    // Binding, and KIR lowering then fell through to the built-in-array
    // fallback path: kk_array_set on a receiver that isn't an array, using
    // only the first index and silently discarding the rest.
    @Test
    func testInferIndexedCompoundAssignMissingSetOperatorEmitsDiagnostic() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let boxClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("GetOnlyBox"),
            fqName: [fixture.interner.intern("GetOnlyBox")],
            declSite: nil,
            visibility: .public
        )
        let boxType = fixture.types.make(.classType(ClassType(classSymbol: boxClass, args: [], nullability: .nonNull)))

        let getSymbol = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("get"),
            fqName: [fixture.interner.intern("GetOnlyBox"), fixture.interner.intern("get")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(boxClass, for: getSymbol)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: boxType,
                parameterTypes: [fixture.types.intType],
                returnType: fixture.types.intType,
                valueParameterSymbols: [SymbolID(rawValue: 200)]
            ),
            for: getSymbol
        )
        // Deliberately no `set` symbol defined on GetOnlyBox.

        let boxLocalSymbol = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("box"),
            fqName: [fixture.interner.intern("box")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("box")] = (boxType, boxLocalSymbol, false, true)

        let receiverExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("box"), range))
        let indexExpr = fixture.astArena.appendExpr(.intLiteral(0, range))
        let valueExpr = fixture.astArena.appendExpr(.intLiteral(1, range))
        let targetExpr = fixture.astArena.appendExpr(
            .indexedCompoundAssign(
                op: .plusAssign,
                receiver: receiverExpr,
                indices: [indexExpr],
                value: valueExpr,
                range: range
            )
        )

        let inferred = fixture.driver.localDeclChecker.inferIndexedCompoundAssignExpr(
            targetExpr,
            op: .plusAssign,
            receiverExpr: receiverExpr,
            indices: [indexExpr],
            valueExpr: valueExpr,
            range: range,
            ctx: ctx,
            locals: &locals
        )

        #expect(inferred == fixture.types.errorType)
        #expect(fixture.bindings.exprType(for: targetExpr) == fixture.types.errorType)
        #expect(fixture.bindings.indexedCompoundAssignOperatorBinding(for: targetExpr) == nil)
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test
    func testInferIndexedCompoundAssignFallbackAndMultipleIndicesError() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        // The raw-array fallback is reserved for bundled kotlin.<Name> arrays;
        // a source-level `IntArray` is an ordinary class (KUU-3615).
        let intArraySymbol = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("IntArray"),
            fqName: [fixture.interner.intern("kotlin"), fixture.interner.intern("IntArray")],
            declSite: nil,
            visibility: .public
        )
        let intArrayType = fixture.types.make(
            .classType(ClassType(classSymbol: intArraySymbol, args: [], nullability: .nonNull))
        )

        let localArray = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("arr"),
            fqName: [fixture.interner.intern("arr")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("arr")] = (intArrayType, localArray, true, true)

        let receiverExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("arr"), range))
        let i0 = fixture.astArena.appendExpr(.intLiteral(0, range))
        let i1 = fixture.astArena.appendExpr(.intLiteral(1, range))
        let valueExpr = fixture.astArena.appendExpr(.intLiteral(2, range))

        let targetOK = fixture.astArena.appendExpr(
            .indexedCompoundAssign(
                op: .plusAssign,
                receiver: receiverExpr,
                indices: [i0],
                value: valueExpr,
                range: range
            )
        )
        let inferredOK = fixture.driver.localDeclChecker.inferIndexedCompoundAssignExpr(
            targetOK,
            op: .plusAssign,
            receiverExpr: receiverExpr,
            indices: [i0],
            valueExpr: valueExpr,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(inferredOK == fixture.types.unitType)

        let targetError = fixture.astArena.appendExpr(
            .indexedCompoundAssign(
                op: .plusAssign,
                receiver: receiverExpr,
                indices: [i0, i1],
                value: valueExpr,
                range: range
            )
        )
        let inferredError = fixture.driver.localDeclChecker.inferIndexedCompoundAssignExpr(
            targetError,
            op: .plusAssign,
            receiverExpr: receiverExpr,
            indices: [i0, i1],
            valueExpr: valueExpr,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(inferredError == fixture.types.errorType)
        #expect(fixture.bindings.exprType(for: targetError) == fixture.types.errorType)
    }

    @Test
    func testInferCustomArithmeticOperatorOverloadsResolvesMemberCandidates() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let counterClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Counter"),
            fqName: [fixture.interner.intern("Counter")],
            declSite: nil,
            visibility: .public
        )
        let counterType = fixture.types.make(.classType(ClassType(classSymbol: counterClass, args: [], nullability: .nonNull)))

        func defineCounterOperator(
            _ name: String,
            parameterTypes: [TypeID],
            returnType: TypeID,
            flags: SymbolFlags = [.operatorFunction]
        ) -> SymbolID {
            let symbol = fixture.symbols.define(
                kind: .function,
                name: fixture.interner.intern(name),
                fqName: [fixture.interner.intern("Counter"), fixture.interner.intern(name)],
                declSite: nil,
                visibility: .public,
                flags: flags
            )
            fixture.symbols.setParentSymbol(counterClass, for: symbol)
            fixture.symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: counterType,
                    parameterTypes: parameterTypes,
                    returnType: returnType
                ),
                for: symbol
            )
            return symbol
        }

        let plusSymbol = defineCounterOperator("plus", parameterTypes: [counterType], returnType: counterType)
        let minusSymbol = defineCounterOperator("minus", parameterTypes: [counterType], returnType: counterType)
        let timesSymbol = defineCounterOperator("times", parameterTypes: [counterType], returnType: counterType)
        let divSymbol = defineCounterOperator("div", parameterTypes: [counterType], returnType: counterType)
        let remSymbol = defineCounterOperator("rem", parameterTypes: [counterType], returnType: counterType)
        let unaryPlusSymbol = defineCounterOperator("unaryPlus", parameterTypes: [], returnType: counterType)
        let unaryMinusSymbol = defineCounterOperator("unaryMinus", parameterTypes: [], returnType: counterType)

        let mutableCounterClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("MutableCounter"),
            fqName: [fixture.interner.intern("MutableCounter")],
            declSite: nil,
            visibility: .public
        )
        let mutableCounterType = fixture.types.make(.classType(ClassType(classSymbol: mutableCounterClass, args: [], nullability: .nonNull)))

        func defineCompoundAssignOperator(_ name: String) -> SymbolID {
            let symbol = fixture.symbols.define(
                kind: .function,
                name: fixture.interner.intern(name),
                fqName: [fixture.interner.intern("MutableCounter"), fixture.interner.intern(name)],
                declSite: nil,
                visibility: .public,
                flags: [.operatorFunction]
            )
            fixture.symbols.setParentSymbol(mutableCounterClass, for: symbol)
            fixture.symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: mutableCounterType,
                    parameterTypes: [counterType],
                    returnType: fixture.types.unitType
                ),
                for: symbol
            )
            return symbol
        }

        let plusAssignSymbol = defineCompoundAssignOperator("plusAssign")
        let minusAssignSymbol = defineCompoundAssignOperator("minusAssign")
        let timesAssignSymbol = defineCompoundAssignOperator("timesAssign")
        let divAssignSymbol = defineCompoundAssignOperator("divAssign")
        let remAssignSymbol = defineCompoundAssignOperator("remAssign")

        let toggleClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Toggle"),
            fqName: [fixture.interner.intern("Toggle")],
            declSite: nil,
            visibility: .public
        )
        let toggleType = fixture.types.make(.classType(ClassType(classSymbol: toggleClass, args: [], nullability: .nonNull)))
        let notSymbol = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("not"),
            fqName: [fixture.interner.intern("Toggle"), fixture.interner.intern("not")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(toggleClass, for: notSymbol)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: toggleType,
                parameterTypes: [],
                returnType: toggleType
            ),
            for: notSymbol
        )

        let counterLocal = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("counter"),
            fqName: [fixture.interner.intern("counter")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("counter")] = (counterType, counterLocal, false, true)

        let mutableLocal = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("mutable"),
            fqName: [fixture.interner.intern("mutable")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("mutable")] = (mutableCounterType, mutableLocal, true, true)

        let toggleLocal = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("toggle"),
            fqName: [fixture.interner.intern("toggle")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("toggle")] = (toggleType, toggleLocal, false, true)

        let counterExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("counter"), range))
        let toggleExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("toggle"), range))
        let rhsExpr = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("counter"), range))

        let unaryPlusExpr = fixture.astArena.appendExpr(.unaryExpr(op: .unaryPlus, operand: counterExpr, range: range))
        let unaryMinusExpr = fixture.astArena.appendExpr(.unaryExpr(op: .unaryMinus, operand: counterExpr, range: range))
        let plusExpr = fixture.astArena.appendExpr(.binary(op: .add, lhs: counterExpr, rhs: rhsExpr, range: range))
        let minusExpr = fixture.astArena.appendExpr(.binary(op: .subtract, lhs: counterExpr, rhs: rhsExpr, range: range))
        let timesExpr = fixture.astArena.appendExpr(.binary(op: .multiply, lhs: counterExpr, rhs: rhsExpr, range: range))
        let divExpr = fixture.astArena.appendExpr(.binary(op: .divide, lhs: counterExpr, rhs: rhsExpr, range: range))
        let remExpr = fixture.astArena.appendExpr(.binary(op: .modulo, lhs: counterExpr, rhs: rhsExpr, range: range))
        let notExpr = fixture.astArena.appendExpr(.unaryExpr(op: .not, operand: toggleExpr, range: range))
        let plusAssignExpr = fixture.astArena.appendExpr(.compoundAssign(op: .plusAssign, name: fixture.interner.intern("mutable"), value: rhsExpr, range: range))
        let minusAssignExpr = fixture.astArena.appendExpr(.compoundAssign(op: .minusAssign, name: fixture.interner.intern("mutable"), value: rhsExpr, range: range))
        let timesAssignExpr = fixture.astArena.appendExpr(.compoundAssign(op: .timesAssign, name: fixture.interner.intern("mutable"), value: rhsExpr, range: range))
        let divAssignExpr = fixture.astArena.appendExpr(.compoundAssign(op: .divAssign, name: fixture.interner.intern("mutable"), value: rhsExpr, range: range))
        let remAssignExpr = fixture.astArena.appendExpr(.compoundAssign(op: .modAssign, name: fixture.interner.intern("mutable"), value: rhsExpr, range: range))

        let operatorCases: [(ExprID, SymbolID, String, TypeID)] = [
            (unaryPlusExpr, unaryPlusSymbol, "unaryPlus", counterType),
            (unaryMinusExpr, unaryMinusSymbol, "unaryMinus", counterType),
            (plusExpr, plusSymbol, "plus", counterType),
            (minusExpr, minusSymbol, "minus", counterType),
            (timesExpr, timesSymbol, "times", counterType),
            (divExpr, divSymbol, "div", counterType),
            (remExpr, remSymbol, "rem", counterType),
            (notExpr, notSymbol, "not", toggleType),
            (plusAssignExpr, plusAssignSymbol, "plusAssign", fixture.types.unitType),
            (minusAssignExpr, minusAssignSymbol, "minusAssign", fixture.types.unitType),
            (timesAssignExpr, timesAssignSymbol, "timesAssign", fixture.types.unitType),
            (divAssignExpr, divAssignSymbol, "divAssign", fixture.types.unitType),
            (remAssignExpr, remAssignSymbol, "remAssign", fixture.types.unitType),
        ]

        for (exprID, expectedSymbol, expectedName, expectedType) in operatorCases {
            let inferred = fixture.driver.inferExpr(exprID, ctx: ctx, locals: &locals)
            #expect(inferred == expectedType, "Unexpected type for \(expectedName)")
            #expect(fixture.bindings.exprType(for: exprID) == expectedType, "Unexpected bound type for \(expectedName)")
            #expect(fixture.bindings.callBinding(for: exprID)?.chosenCallee == expectedSymbol, "Unexpected callee for \(expectedName)")
        }
    }

    @Test
    func testInferLocalFunDeclExprBindsFunctionForAllBodyKinds() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let intTypeRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("Int")], args: [], nullable: false)
        )

        let bodyExpr = fixture.astArena.appendExpr(.intLiteral(10, range))
        let bodyExpr2 = fixture.astArena.appendExpr(.intLiteral(11, range))

        let exprFunID = ExprID(rawValue: 500)
        let exprResult = fixture.driver.localDeclChecker.inferLocalFunDeclExpr(
            exprFunID,
            name: fixture.interner.intern("exprFun"),
            valueParams: [ValueParamDecl(name: fixture.interner.intern("x"), type: intTypeRef)],
            returnTypeRef: intTypeRef,
            body: .expr(bodyExpr, range),
            isSuspend: true,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(exprResult == fixture.types.unitType)
        #expect(fixture.bindings.exprType(for: exprFunID) == fixture.types.unitType)

        let blockFunID = ExprID(rawValue: 501)
        let blockResult = fixture.driver.localDeclChecker.inferLocalFunDeclExpr(
            blockFunID,
            name: fixture.interner.intern("blockFun"),
            valueParams: [ValueParamDecl(name: fixture.interner.intern("x"), type: intTypeRef)],
            returnTypeRef: intTypeRef,
            body: .block([bodyExpr, bodyExpr2], range),
            isSuspend: false,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(blockResult == fixture.types.unitType)

        let unitFunID = ExprID(rawValue: 502)
        let unitResult = fixture.driver.localDeclChecker.inferLocalFunDeclExpr(
            unitFunID,
            name: fixture.interner.intern("unitFun"),
            valueParams: [],
            returnTypeRef: nil,
            body: .unit,
            isSuspend: false,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(unitResult == fixture.types.unitType)

        #expect(locals[fixture.interner.intern("exprFun")] != nil)
        #expect(locals[fixture.interner.intern("blockFun")] != nil)
        #expect(locals[fixture.interner.intern("unitFun")] != nil)

        let exprFunSymbol = fixture.bindings.identifierSymbol(for: exprFunID)
        #expect(fixture.symbols.symbol(exprFunSymbol ?? .invalid)?.kind == .function)
        #expect(fixture.symbols.symbol(exprFunSymbol ?? .invalid)?.flags.contains(.suspendFunction) ?? false)
        #expect(fixture.symbols.functionSignature(for: exprFunSymbol ?? .invalid)?.isSuspend ?? false)
    }

    @Test
    func testInferDestructuringDeclUsesMemberAndFallbackComponents() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let pairClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Pair"),
            fqName: [fixture.interner.intern("Pair")],
            declSite: nil,
            visibility: .public
        )
        let pairType = fixture.types.make(.classType(ClassType(classSymbol: pairClass, args: [], nullability: .nonNull)))

        let component1 = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("component1"),
            fqName: [fixture.interner.intern("Pair"), fixture.interner.intern("component1")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(pairClass, for: component1)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: pairType, parameterTypes: [], returnType: fixture.types.intType),
            for: component1
        )

        let component2 = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("component2"),
            fqName: [fixture.interner.intern("Pair"), fixture.interner.intern("component2")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setParentSymbol(pairClass, for: component2)
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: pairType, parameterTypes: [], returnType: fixture.types.stringType),
            for: component2
        )

        let pairLocalSymbol = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("pair"),
            fqName: [fixture.interner.intern("pair")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("pair")] = (pairType, pairLocalSymbol, false, true)

        let initializer = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("pair"), range))
        let destructuringID = ExprID(rawValue: 600)

        let inferred = fixture.driver.controlFlowChecker.inferDestructuringDeclExpr(
            destructuringID,
            names: [fixture.interner.intern("a"), fixture.interner.intern("b")],
            isMutable: false,
            initializer: initializer,
            range: range,
            ctx: ctx,
            locals: &locals
        )

        #expect(inferred == fixture.types.unitType)
        #expect(locals[fixture.interner.intern("a")]?.type == fixture.types.intType)
        #expect(locals[fixture.interner.intern("b")]?.type == fixture.types.stringType)

        let otherClass = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Other"),
            fqName: [fixture.interner.intern("Other")],
            declSite: nil,
            visibility: .public
        )
        let otherType = fixture.types.make(.classType(ClassType(classSymbol: otherClass, args: [], nullability: .nonNull)))
        let fallbackFn = fixture.symbols.define(
            kind: .function,
            name: fixture.interner.intern("component1"),
            fqName: [fixture.interner.intern("component1")],
            declSite: nil,
            visibility: .public,
            flags: [.operatorFunction]
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: otherType, parameterTypes: [], returnType: fixture.types.booleanType),
            for: fallbackFn
        )

        let otherLocalSymbol = fixture.symbols.define(
            kind: .local,
            name: fixture.interner.intern("other"),
            fqName: [fixture.interner.intern("other")],
            declSite: nil,
            visibility: .private
        )
        locals[fixture.interner.intern("other")] = (otherType, otherLocalSymbol, false, true)
        let otherInit = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("other"), range))

        let fallbackID = ExprID(rawValue: 601)
        _ = fixture.driver.controlFlowChecker.inferDestructuringDeclExpr(
            fallbackID,
            names: [fixture.interner.intern("c")],
            isMutable: true,
            initializer: otherInit,
            range: range,
            ctx: ctx,
            locals: &locals
        )

        #expect(locals[fixture.interner.intern("c")]?.type == fixture.types.booleanType)
    }

    @Test
    func testInferForDestructuringExprAndRangeDetection() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        var locals: LocalBindings = [:]
        let range = makeRange()

        let lhs = fixture.astArena.appendExpr(.intLiteral(0, range))
        let rhs = fixture.astArena.appendExpr(.intLiteral(3, range))
        let rangeExpr = fixture.astArena.appendExpr(.binary(op: .rangeTo, lhs: lhs, rhs: rhs, range: range))
        let bodyExpr = fixture.astArena.appendExpr(.intLiteral(1, range))

        let loopID = ExprID(rawValue: 700)
        let inferred = fixture.driver.controlFlowChecker.inferForDestructuringExpr(
            loopID,
            names: [fixture.interner.intern("x"), nil],
            iterableExpr: rangeExpr,
            bodyExpr: bodyExpr,
            syntax: .parentheses,
            range: range,
            ctx: ctx,
            locals: &locals
        )
        #expect(inferred == fixture.types.unitType)
        #expect(fixture.bindings.exprType(for: loopID) == fixture.types.unitType)
        #expect(ControlFlowTypeChecker.isRangeExpression(rangeExpr, ast: fixture.ast))
        let rangeUntilExpr = fixture.astArena.appendExpr(.binary(op: .rangeUntil, lhs: lhs, rhs: rhs, range: range))
        let downToExpr = fixture.astArena.appendExpr(.binary(op: .downTo, lhs: lhs, rhs: rhs, range: range))
        let stepExpr = fixture.astArena.appendExpr(.binary(op: .step, lhs: lhs, rhs: rhs, range: range))
        let addExpr = fixture.astArena.appendExpr(.binary(op: .add, lhs: lhs, rhs: rhs, range: range))
        #expect(ControlFlowTypeChecker.isRangeExpression(rangeUntilExpr, ast: fixture.ast))
        #expect(ControlFlowTypeChecker.isRangeExpression(downToExpr, ast: fixture.ast))
        #expect(ControlFlowTypeChecker.isRangeExpression(stepExpr, ast: fixture.ast))
        #expect(!(ControlFlowTypeChecker.isRangeExpression(addExpr, ast: fixture.ast)))
        #expect(!ControlFlowTypeChecker.isRangeExpression(lhs, ast: fixture.ast))
        #expect(!ControlFlowTypeChecker.isRangeExpression(bodyExpr, ast: fixture.ast))
        #expect(!(ControlFlowTypeChecker.isRangeExpression(ExprID(rawValue: 9999), ast: fixture.ast)))
    }

    @Test
    func testEmitSubtypeConstraintEmitsPlatformWarningWithRange() {
        let fixture = makeTypeCheckFixture()
        let range = makeRange(start: 10, end: 20)
        let platformAny = fixture.types.withNullability(.platformType, for: fixture.types.anyType)
        fixture.driver.emitSubtypeConstraint(
            left: platformAny,
            right: fixture.types.anyType,
            range: range,
            solver: ConstraintSolver(),
            sema: fixture.sema,
            diagnostics: fixture.diagnostics
        )
        let warning = fixture.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-PLATFORM" }
        #expect(warning != nil)
        #expect(warning?.primaryRange == range)
    }

    @Test
    func testEmitSubtypeConstraintSuppressesPlatformWarningWhenFlagIsSet() {
        let fixture = makeTypeCheckFixture()
        let range = makeRange(start: 30, end: 40)
        let platformAny = fixture.types.withNullability(.platformType, for: fixture.types.anyType)
        fixture.driver.emitSubtypeConstraint(
            left: platformAny,
            right: fixture.types.anyType,
            range: range,
            solver: ConstraintSolver(),
            sema: fixture.sema,
            diagnostics: fixture.diagnostics,
            suppressPlatformWarning: true
        )
        #expect(!(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" }))
    }

    @Test
    func testEmitSubtypeConstraintSkipsPlatformWarningWithoutRange() {
        let fixture = makeTypeCheckFixture()
        let platformAny = fixture.types.withNullability(.platformType, for: fixture.types.anyType)
        fixture.driver.emitSubtypeConstraint(
            left: platformAny,
            right: fixture.types.anyType,
            range: nil,
            solver: ConstraintSolver(),
            sema: fixture.sema,
            diagnostics: fixture.diagnostics
        )
        #expect(!(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" }))
    }

    @Test
    func testEmitSubtypeConstraintSkipsPlatformWarningInBundledStdlib() {
        let sourceManager = SourceManager()
        let bundledFile = sourceManager.addFile(
            path: "__bundled_kotlin/collections/Atomics.kt",
            contents: Data("package kotlin.collections\n".utf8),
            origin: .bundledStdlib
        )
        let residualFile = sourceManager.addFile(
            path: "<residual>/java/util/concurrent/atomic/AtomicReference.kt",
            contents: Data("package java.util.concurrent.atomic\n".utf8),
            origin: .residualStdlib
        )
        let fixture = makeTypeCheckFixture(sourceManager: sourceManager)
        let platformAny = fixture.types.withNullability(.platformType, for: fixture.types.anyType)
        for file in [bundledFile, residualFile] {
            fixture.driver.emitSubtypeConstraint(
                left: platformAny,
                right: fixture.types.anyType,
                range: makeRange(file: file, start: 10, end: 20),
                solver: ConstraintSolver(),
                sema: fixture.sema,
                diagnostics: fixture.diagnostics
            )
        }
        #expect(!(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" }))
    }

    @Test
    func qualifiedEnumEntryReceiverUsesOnlyTheLastMatchingLabel() {
        let fixture = makeTypeCheckFixture()
        let base = fixture.makeInferenceContext()
        let label = fixture.interner.intern("A")

        func enumReceiver(_ name: String) -> (owner: SymbolID, type: TypeID, entry: SymbolID) {
            let ownerName = fixture.interner.intern(name)
            let owner = fixture.symbols.define(
                kind: .enumClass, name: ownerName, fqName: [ownerName],
                declSite: nil, visibility: .public
            )
            let type = fixture.types.make(.classType(ClassType(classSymbol: owner)))
            let entry = fixture.symbols.define(
                kind: .field, name: label, fqName: [ownerName, label],
                declSite: nil, visibility: .public
            )
            fixture.symbols.setParentSymbol(owner, for: entry)
            return (owner, type, entry)
        }

        let outer = enumReceiver("Outer")
        let inner = enumReceiver("Inner")
        #expect(base.enumEntryReceiverSymbol(forQualifiedThisLabel: label) == nil)
        let outerContext = base.withOuterReceiver(label: label, type: outer.type, symbol: outer.owner)
        #expect(outerContext.enumEntryReceiverSymbol(forQualifiedThisLabel: label) == outer.entry)
        let innerContext = outerContext.withOuterReceiver(label: label, type: inner.type, symbol: inner.owner)
        #expect(innerContext.enumEntryReceiverSymbol(forQualifiedThisLabel: label) == inner.entry)
        let noSymbol = innerContext.withOuterReceiver(label: label, type: fixture.types.intType)
        #expect(noSymbol.resolveQualifiedThis(label: label) == fixture.types.intType)
        #expect(noSymbol.enumEntryReceiverSymbol(forQualifiedThisLabel: label) == nil)
        #expect(innerContext.enumEntryReceiverSymbol(forQualifiedThisLabel: fixture.interner.intern("missing")) == nil)
        #expect(outerContext.enumEntryReceiverSymbol(forQualifiedThisLabel: label) == outer.entry)
    }

    @Test
    func testEmitSubtypeConstraintEmitsPlatformWarningInUserSource() {
        let sourceManager = SourceManager()
        let userFile = sourceManager.addFile(
            path: "Main.kt",
            contents: Data("fun main() {}\n".utf8),
            origin: .user
        )
        let fixture = makeTypeCheckFixture(sourceManager: sourceManager)
        let platformAny = fixture.types.withNullability(.platformType, for: fixture.types.anyType)
        fixture.driver.emitSubtypeConstraint(
            left: platformAny,
            right: fixture.types.anyType,
            range: makeRange(file: userFile, start: 10, end: 20),
            solver: ConstraintSolver(),
            sema: fixture.sema,
            diagnostics: fixture.diagnostics
        )
        #expect(fixture.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" })
    }
}

struct TypeCheckFixture {
    let interner: StringInterner
    let diagnostics: DiagnosticEngine
    let symbols: SymbolTable
    let types: TypeSystem
    let bindings: BindingTable
    let sema: SemaModule
    let astArena: ASTArena
    let ast: ASTModule
    let resolver: OverloadResolver
    let dataFlow: DataFlowAnalyzer
    let driver: TypeCheckDriver

    func makeInferenceContext() -> TypeInferenceContext {
        let scope = FileScope(parent: nil, symbols: symbols)
        return TypeInferenceContext(
            ast: ast,
            sema: sema,
            resolver: resolver,
            dataFlow: dataFlow,
            interner: interner,
            scope: scope,
            implicitReceiverType: nil,
            loopDepth: 0,
            loopLabelStack: [], lambdaLabelStack: [],
            exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(),
            currentFileID: FileID(rawValue: 0),
            enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: symbols, interner: interner),
            outerReceiverTypes: [],
            semaCacheContext: nil,
            useNewInference: false,
            useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false,
            globalOptInMarkerNames: []
        )
    }
}

func makeTypeCheckFixture(sourceManager: SourceManager? = nil) -> TypeCheckFixture {
    let interner = StringInterner()
    let diagnostics = DiagnosticEngine()
    let symbols = SymbolTable()
    let types = TypeSystem()
    let bindings = BindingTable()
    let sema = SemaModule(
        symbols: symbols,
        types: types,
        bindings: bindings,
        diagnostics: diagnostics
    )

    let astArena = ASTArena()
    let ast = ASTModule(
        files: [
            ASTFile(
                fileID: FileID(rawValue: 0),
                packageFQName: [interner.intern("pkg")],
                imports: [],
                topLevelDecls: [],
                scriptBody: []
            ),
        ],
        arena: astArena,
        declarationCount: 0,
        tokenCount: 0
    )

    let resolver = OverloadResolver()
    let dataFlow = DataFlowAnalyzer()
    let driver = TypeCheckDriver(
        ast: ast,
        sema: sema,
        sourceManager: sourceManager,
        solver: ConstraintSolver(),
        resolver: resolver,
        dataFlow: dataFlow,
        interner: interner,
        diagnostics: diagnostics,
        semaCacheContext: nil
    )

    return TypeCheckFixture(
        interner: interner,
        diagnostics: diagnostics,
        symbols: symbols,
        types: types,
        bindings: bindings,
        sema: sema,
        astArena: astArena,
        ast: ast,
        resolver: resolver,
        dataFlow: dataFlow,
        driver: driver
    )
}
