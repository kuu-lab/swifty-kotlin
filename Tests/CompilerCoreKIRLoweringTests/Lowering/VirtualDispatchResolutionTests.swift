#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct VirtualDispatchTests {

    func makeVtableFixture() -> (
        interner: StringInterner,
        arena: KIRArena,
        types: TypeSystem,
        symbols: SymbolTable,
        classSym: SymbolID,
        subclassSym: SymbolID,
        methodSym: SymbolID,
        receiverParamSym: SymbolID,
        callerSym: SymbolID,
        module: KIRModule
    ) {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let anyType = types.anyType

        let classSym = symbols.define(
            kind: .class,
            name: interner.intern("Animal"),
            fqName: [interner.intern("Animal")],
            declSite: nil,
            visibility: .public
        )
        let subclassSym = symbols.define(
            kind: .class,
            name: interner.intern("Dog"),
            fqName: [interner.intern("Dog")],
            declSite: nil,
            visibility: .public
        )
        symbols.setDirectSupertypes([classSym], for: subclassSym)

        let methodSym = symbols.define(
            kind: .function,
            name: interner.intern("speak"),
            fqName: [interner.intern("Animal"), interner.intern("speak")],
            declSite: nil,
            visibility: .public
        )
        symbols.setParentSymbol(classSym, for: methodSym)

        let receiverParamSym = symbols.define(
            kind: .local,
            name: interner.intern("this"),
            fqName: [interner.intern("Animal"), interner.intern("speak"), interner.intern("this")],
            declSite: nil,
            visibility: .internal
        )

        // Function signature for speak: () -> Unit. The receiver must stay
        // unset — an `Any` receiver type is interpreted as an extension
        // receiver, which resolveVirtualDispatchKind keeps on static
        // dispatch (#9185).
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: types.unitType,
                valueParameterSymbols: []
            ),
            for: methodSym
        )

        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 0,
                instanceSizeWords: 2,
                vtableSlots: [methodSym: 0],
                itableSlots: [:],
                superClass: nil
            ),
            for: classSym
        )

        let callerSym = symbols.define(
            kind: .function,
            name: interner.intern("callSpeak"),
            fqName: [interner.intern("callSpeak")],
            declSite: nil,
            visibility: .public
        )
        let callerParamSym = symbols.define(
            kind: .local,
            name: interner.intern("animal"),
            fqName: [interner.intern("callSpeak"), interner.intern("animal")],
            declSite: nil,
            visibility: .internal
        )

        let receiverExpr = arena.appendExpr(.symbolRef(callerParamSym), type: anyType)
        let resultExpr = arena.appendExpr(.temporary(1), type: types.unitType)

        let methodFn = KIRFunction(
            symbol: methodSym,
            name: interner.intern("speak"),
            params: [KIRParameter(symbol: receiverParamSym, type: anyType)],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("callSpeak"),
            params: [KIRParameter(symbol: callerParamSym, type: anyType)],
            returnType: types.unitType,
            body: [
                .virtualCall(
                    symbol: methodSym,
                    callee: interner.intern("speak"),
                    receiver: receiverExpr,
                    arguments: [],
                    result: resultExpr,
                    canThrow: false,
                    dispatch: .vtable(slot: 0)
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(methodFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)

        return (interner, arena, types, symbols, classSym, subclassSym, methodSym, receiverParamSym, callerSym, module)
    }

    @Test func testKIRDispatchKindVtableEquality() {
        let firstKind = KIRDispatchKind.vtable(slot: 3)
        let secondKind = KIRDispatchKind.vtable(slot: 3)
        let thirdKind = KIRDispatchKind.vtable(slot: 5)
        #expect(firstKind == secondKind, "vtable with same slot should be equal")
        #expect(firstKind != thirdKind, "vtable with different slot should not be equal")
    }

    @Test func testKIRDispatchKindItableEquality() {
        let firstKind = KIRDispatchKind.itable(interfaceSlot: 1, methodSlot: 2)
        let secondKind = KIRDispatchKind.itable(interfaceSlot: 1, methodSlot: 2)
        let thirdKind = KIRDispatchKind.itable(interfaceSlot: 1, methodSlot: 3)
        let fourthKind = KIRDispatchKind.itable(interfaceSlot: 0, methodSlot: 2)
        #expect(firstKind == secondKind)
        #expect(firstKind != thirdKind, "different methodSlot should not be equal")
        #expect(firstKind != fourthKind, "different interfaceSlot should not be equal")
    }

    @Test func testKIRDispatchKindVtableNotEqualToItable() {
        let vtable = KIRDispatchKind.vtable(slot: 0)
        let itable = KIRDispatchKind.itable(interfaceSlot: 0, methodSlot: 0)
        #expect(vtable != itable, "vtable and itable should never be equal")
    }

    @Test func testVirtualCallInstructionStoresReceiverSeparately() {
        let arena = KIRArena()
        let types = TypeSystem()
        let receiverExpr = arena.appendExpr(.temporary(0), type: types.anyType)
        let argExpr = arena.appendExpr(.temporary(1), type: types.anyType)
        let resultExpr = arena.appendExpr(.temporary(2), type: types.unitType)

        let instruction = KIRInstruction.virtualCall(
            symbol: SymbolID(rawValue: 10),
            callee: InternedString(rawValue: 1),
            receiver: receiverExpr,
            arguments: [argExpr],
            result: resultExpr,
            canThrow: false,
            dispatch: .vtable(slot: 0)
        )

        guard case let .virtualCall(_, _, receiver, arguments, _, _, _, _) = instruction else {
            Issue.record("Expected virtualCall instruction")
            return
        }
        #expect(receiver == receiverExpr, "Receiver should be stored separately")
        #expect(arguments.count == 1, "Arguments should contain only the actual argument, not receiver")
        #expect(arguments[0] == argExpr, "First argument should be the method arg, not receiver")
        #expect(arguments[0] != receiverExpr, "Receiver should not be in arguments array")
    }

    @Test func testABILoweringBoxesIntArgumentForVirtualCall() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let intType = types.make(.primitive(.int, .nonNull))
        let anyNullableType = types.make(.any(.nullable))

        let callerSym = SymbolID(rawValue: 4000)
        let targetSym = SymbolID(rawValue: 4001)
        let targetParamSym = SymbolID(rawValue: 4002)

        let targetName = interner.intern("virtualAcceptAny")

        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [anyNullableType],
                returnType: types.unitType,
                valueParameterSymbols: [targetParamSym]
            ),
            for: targetSym
        )

        let receiverExpr = arena.appendExpr(.temporary(0), type: types.anyType)
        let argExpr = arena.appendExpr(.intLiteral(42), type: intType)
        let resultExpr = arena.appendExpr(.temporary(2), type: types.unitType)

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .virtualCall(
                    symbol: targetSym,
                    callee: targetName,
                    receiver: receiverExpr,
                    arguments: [argExpr],
                    result: resultExpr,
                    canThrow: false,
                    dispatch: .vtable(slot: 0)
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)

        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        try runLowering(module: module, interner: interner, moduleName: "ABIBoxVirtual", sema: sema)

        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let callees = lowered.body.compactMap { instruction -> String? in
            switch instruction {
            case let .call(_, callee, _, _, _, _, _, _):
                return interner.resolve(callee)
            case let .virtualCall(_, callee, _, _, _, _, _, _):
                return "vc:" + interner.resolve(callee)
            default:
                return nil
            }
        }
        #expect(callees.contains(LoweringTestRuntime.name("box_int_static")), "Expected kk_box_int_static call for Int -> Any? boxing in virtualCall arg, got: \(callees)")
        #expect(callees.contains("vc:virtualAcceptAny"), "Expected virtualCall to remain after lowering, got: \(callees)")
    }
}

extension VirtualDispatchTests {
    @Test func testHiddenFinalMemberCallsStayDirectInClassHierarchy() throws {
        let source = """
        open class Parser {
            private fun inspect(): Int = 7
            internal fun inspectInternal(): Int = 9
            fun implicit(): Int = inspect()
            fun explicit(): Int = this.inspect()
            fun safe(): Int? = this?.inspect()
            fun reference(): () -> Int = this::inspect
            fun internalHelper(): Int = inspectInternal()
            open fun visible(): Int = 1
            fun control(): Int = visible()
            internal open fun internalVisible(): Int = 3
            fun internalControl(): Int = internalVisible()
        }
        class Child : Parser() {
            override fun visible(): Int = 2
            override fun internalVisible(): Int = 4
        }
        """
        let ctx = try kirContext(from: source, moduleName: "PrivateDispatch", includeStdlib: false)
        try #require(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                if case let .virtualCall(symbol?, _, _, _, _, _, _, _) = instruction {
                    let name = ctx.sema?.symbols.symbol(symbol)?.name
                    #expect(name != ctx.interner.intern("inspect"))
                    #expect(name != ctx.interner.intern("inspectInternal"))
                }
            }
        }
        for caller in ["implicit", "explicit", "safe", "internalHelper"] {
            let body = try findKIRFunctionBody(named: caller, in: module, interner: ctx.interner)
            #expect(body.contains {
                if case let .call(symbol?, _, _, _, _, _, _, _) = $0 {
                    let name = ctx.sema?.symbols.symbol(symbol)?.name
                    return name == ctx.interner.intern("inspect") || name == ctx.interner.intern("inspectInternal")
                }
                return false
            }, "\(caller) must retain the direct helper call")
        }
        for caller in ["control", "internalControl"] {
            let body = try findKIRFunctionBody(named: caller, in: module, interner: ctx.interner)
            #expect(body.contains {
                if case .virtualCall = $0 { return true }
                return false
            }, "Overridable members must retain virtual dispatch")
        }
    }

    @Test func testResolveVtableDispatchReturnsVtableForOpenClassWithSubtypes() {
        let fixture = makeVtableFixture()
        let sema = makeSemaModule(symbols: fixture.symbols, types: fixture.types).ctx
        let loweringContext = KIRLoweringContext()
        loweringContext.initializeSyntheticLambdaSymbolAllocator(sema: sema)
        let driver = KIRLoweringDriver(ctx: loweringContext)
        let callLowerer = CallLowerer(driver: driver)

        let animalType = fixture.types.make(.classType(ClassType(
            classSymbol: fixture.classSym,
            args: [],
            nullability: .nonNull
        )))

        let dispatch = callLowerer.resolveVirtualDispatch(
            callee: fixture.methodSym,
            receiverTypeID: animalType,
            sema: sema,
            interner: fixture.interner
        )

        #expect(dispatch == .vtable(slot: 0))
    }

    @Test func testResolveVtableDispatchReturnsNilForClassWithoutSubtypes() {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let classSym = symbols.define(
            kind: .class,
            name: interner.intern("FinalAnimal"),
            fqName: [interner.intern("FinalAnimal")],
            declSite: nil,
            visibility: .public
        )
        let methodSym = symbols.define(
            kind: .function,
            name: interner.intern("speak"),
            fqName: [interner.intern("FinalAnimal"), interner.intern("speak")],
            declSite: nil,
            visibility: .public
        )
        symbols.setParentSymbol(classSym, for: methodSym)
        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 0,
                instanceSizeWords: 2,
                vtableSlots: [methodSym: 0],
                itableSlots: [:],
                superClass: nil
            ),
            for: classSym
        )

        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        let loweringContext = KIRLoweringContext()
        loweringContext.initializeSyntheticLambdaSymbolAllocator(sema: sema)
        let driver = KIRLoweringDriver(ctx: loweringContext)
        let callLowerer = CallLowerer(driver: driver)

        let receiverType = types.make(.classType(ClassType(
            classSymbol: classSym,
            args: [],
            nullability: .nonNull
        )))

        let dispatch = callLowerer.resolveVirtualDispatch(
            callee: methodSym,
            receiverTypeID: receiverType,
            sema: sema,
            interner: interner
        )

        #expect(dispatch == nil, "Class without subtypes should use static dispatch")
    }

    @Test func testResolveVtableDispatchExpectedSlotWhenEnabled() throws {
        let fixture = makeVtableFixture()
        let sema = makeSemaModule(symbols: fixture.symbols, types: fixture.types).ctx
        let loweringContext = KIRLoweringContext()
        loweringContext.initializeSyntheticLambdaSymbolAllocator(sema: sema)
        let driver = KIRLoweringDriver(ctx: loweringContext)
        let callLowerer = CallLowerer(driver: driver)

        let animalType = fixture.types.make(.classType(ClassType(
            classSymbol: fixture.classSym,
            args: [],
            nullability: .nonNull
        )))

        let dispatch = callLowerer.resolveVirtualDispatch(
            callee: fixture.methodSym,
            receiverTypeID: animalType,
            sema: sema,
            interner: fixture.interner
        )

        guard case let .vtable(slot) = dispatch else {
            Issue.record("Expected vtable dispatch for open class with subtypes, got \(String(describing: dispatch))")
            return
        }
        #expect(slot == 0, "speak should occupy vtable slot 0 in makeVtableFixture")
    }

    @Test func testResolveVtableDispatchSelectsCorrectNonZeroSlot() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let classSym = symbols.define(
            kind: .class,
            name: interner.intern("Shape"),
            fqName: [interner.intern("Shape")],
            declSite: nil,
            visibility: .public
        )
        let subclassSym = symbols.define(
            kind: .class,
            name: interner.intern("Circle"),
            fqName: [interner.intern("Circle")],
            declSite: nil,
            visibility: .public
        )
        symbols.setDirectSupertypes([classSym], for: subclassSym)

        let drawSym = symbols.define(
            kind: .function,
            name: interner.intern("draw"),
            fqName: [interner.intern("Shape"), interner.intern("draw")],
            declSite: nil,
            visibility: .public
        )
        let areaSym = symbols.define(
            kind: .function,
            name: interner.intern("area"),
            fqName: [interner.intern("Shape"), interner.intern("area")],
            declSite: nil,
            visibility: .public
        )
        symbols.setParentSymbol(classSym, for: drawSym)
        symbols.setParentSymbol(classSym, for: areaSym)

        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 0,
                instanceSizeWords: 2,
                vtableSlots: [drawSym: 0, areaSym: 1],
                itableSlots: [:],
                superClass: nil
            ),
            for: classSym
        )

        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        let loweringContext = KIRLoweringContext()
        loweringContext.initializeSyntheticLambdaSymbolAllocator(sema: sema)
        let driver = KIRLoweringDriver(ctx: loweringContext)
        let callLowerer = CallLowerer(driver: driver)

        let shapeType = types.make(.classType(ClassType(
            classSymbol: classSym,
            args: [],
            nullability: .nonNull
        )))

        let drawDispatch = callLowerer.resolveVirtualDispatch(
            callee: drawSym,
            receiverTypeID: shapeType,
            sema: sema,
            interner: interner
        )
        let areaDispatch = callLowerer.resolveVirtualDispatch(
            callee: areaSym,
            receiverTypeID: shapeType,
            sema: sema,
            interner: interner
        )

        guard case let .vtable(drawSlot) = drawDispatch else {
            Issue.record("Expected vtable dispatch for draw, got \(String(describing: drawDispatch))")
            return
        }
        guard case let .vtable(areaSlot) = areaDispatch else {
            Issue.record("Expected vtable dispatch for area, got \(String(describing: areaDispatch))")
            return
        }
        #expect(drawSlot == 0, "draw should occupy vtable slot 0")
        #expect(areaSlot == 1, "area should occupy vtable slot 1")
    }
}
#endif
