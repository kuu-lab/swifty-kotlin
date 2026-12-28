#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test(arguments: [true, false])
    func componentSynthesisRetainsBackingFieldPriorityAndMissingFieldAbort(hasLayout: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ownerName = interner.intern("Record")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public, flags: [.dataType])
        let ownerType = types.make(.classType(ClassType(classSymbol: owner)))
        func child(_ name: String, kind: SymbolKind, parent: SymbolID, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            let base = symbols.symbol(parent)?.fqName ?? [ownerName]
            let symbol = symbols.define(kind: kind, name: id, fqName: base + [id], declSite: nil, visibility: .public, flags: flags)
            symbols.setParentSymbol(parent, for: symbol)
            return symbol
        }
        let constructor = child("<init>", kind: .constructor, parent: owner)
        let params = (1...4).map { child("p\($0)", kind: .valueParameter, parent: constructor) }
        symbols.setFunctionSignature(FunctionSignature(receiverType: ownerType,
            parameterTypes: Array(repeating: types.intType, count: params.count), returnType: ownerType,
            valueParameterSymbols: params), for: constructor)
        let properties = (1...3).map { child("p\($0)", kind: .property, parent: owner) }
        for property in properties { symbols.setPropertyType(types.intType, for: property) }
        let backing1 = child("backing1", kind: .backingField, parent: owner)
        let backing2 = child("backing2", kind: .backingField, parent: owner)
        symbols.setBackingFieldSymbol(backing1, for: properties[0])
        symbols.setBackingFieldSymbol(backing2, for: properties[1])
        if hasLayout {
            symbols.setNominalLayout(NominalLayout(objectHeaderWords: 2, instanceFieldCount: 3, instanceSizeWords: 8,
                fieldOffsets: [backing1: 3, properties[0]: 4, properties[1]: 7],
                vtableSlots: [:], itableSlots: [:], superClass: nil), for: owner)
        }
        let components = (1...6).map { child("component\($0)", kind: .function, parent: owner, flags: [.synthetic]) }
        for component in components {
            symbols.setFunctionSignature(FunctionSignature(receiverType: ownerType, parameterTypes: [], returnType: types.intType), for: component)
        }
        let arena = KIRArena()
        let nominal = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
        let retainedValue = arena.appendExpr(.intLiteral(42), type: types.intType)
        let retainedBody: [KIRInstruction] = [.constValue(result: retainedValue, value: .intLiteral(42)), .returnValue(retainedValue)]
        let retained = arena.appendDecl(.function(KIRFunction(symbol: components[5], name: interner.intern("component6"),
            params: [], returnType: types.intType, body: retainedBody, isSuspend: false, isInline: false)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [nominal, retained])], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let functions = findAllKIRFunctions(in: module)
        #expect(functions.filter { $0.symbol == components[5] }.map(\.body) == [retainedBody])
        for (index, component) in components.prefix(5).enumerated() {
            let fn = try #require(functions.first { $0.symbol == component })
            #expect(fn.params.count == 1 && fn.params.first?.type == ownerType)
            #expect(fn.returnType == types.intType)
            let calls = loweringCalls(in: fn.body)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let result = try #require(call.result)
            #expect(fn.body.last == .returnValue(result))
            #expect(arena.exprType(result) == types.intType && !call.canThrow)
            if hasLayout && index < 2 {
                #expect(call.callee == LoweringTestRuntime.callee("array_get_inbounds", interner: interner))
                #expect(call.arguments.count == 2)
                if call.arguments.count == 2 {
                    #expect(arena.expr(call.arguments[0]) == fn.params.first.map { KIRExprKind.symbolRef($0.symbol) })
                    #expect(arena.expr(call.arguments[1]) == .intLiteral(index == 0 ? 3 : 7))
                }
            } else {
                #expect(call.callee == LoweringTestRuntime.callee("abort_unreachable", interner: interner))
                #expect(call.arguments.isEmpty)
            }
        }
    }
}

extension LoweringPassRegressionTests {

    @Test
    func dataClassArrayMemberPlanSelectsExactOverloadAndAnnotationRoute() throws {
        let array = SymbolID(rawValue: 10)
        let other = SymbolID(rawValue: 20)
        let cases: [(Bool, Bool, [SymbolID], LeanDataClassArrayMemberPlanner.Route, UInt64)] = [
            (false, true, [other, array, array], .contentExtension, 1),
            (false, true, [array, other], .contentExtension, 0),
            (true, true, [array], .annotationArray, .max),
            (false, true, [other], .fallback, .max),
            (false, false, [array], .fallback, .max),
        ]
        for (annotation, arrayLike, candidates, route, index) in cases {
            let result = try #require(LeanDataClassArrayMemberPlanner.decision(
                isAnnotationClass: annotation, isArrayLike: arrayLike,
                arrayClassSymbol: array, candidateReceiverClassSymbols: candidates
            ))
            #expect(result.route == route)
            #expect(result.candidateIndex == index)
        }
    }

    @Test
    func synthesizedArrayMembersUsePlannedKIRRoutes() throws {
        let source = """
        data class PrimitiveArrays(val values: IntArray, val nullable: IntArray?)
        data class GenericArrays<T>(val values: Array<T>, val nullable: Array<T>?)
        annotation class AnnotationArrays(val values: IntArray, val names: Array<String>)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "DataClassArrayMemberPlan", emit: .kirDump, includeStdlib: true
            )
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError)

            let sema = try #require(ctx.sema)
            let module = try #require(ctx.kir)
            let kotlin = ctx.interner.intern("kotlin")
            let collections = ctx.interner.intern("collections")

            func syntheticMethod(owner: String, method: String) throws -> KIRFunction {
                let ownerName = ctx.interner.intern(owner)
                let methodName = ctx.interner.intern(method)
                let symbol = try #require(
                    sema.symbols.lookupAll(fqName: [ownerName, methodName]).first {
                        sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                    },
                    "Expected synthesized \(owner).\(method)"
                )
                return try #require(findAllKIRFunctions(in: module).first { $0.symbol == symbol })
            }

            func calls(in function: KIRFunction) -> [(symbol: SymbolID?, callee: String)] {
                function.body.compactMap { instruction in
                    guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return nil }
                    return (symbol, ctx.interner.resolve(callee))
                }
            }

            func arrayExtensionCalls(in function: KIRFunction, member: String) -> [SymbolID] {
                let fqName = [kotlin, collections, ctx.interner.intern(member)]
                return calls(in: function).compactMap { call in
                    guard let symbol = call.symbol, sema.symbols.symbol(symbol)?.fqName == fqName else { return nil }
                    return symbol
                }
            }

            func receiverClassSymbols(of symbols: [SymbolID]) throws -> Set<SymbolID> {
                var result: Set<SymbolID> = []
                for symbol in symbols {
                    let signature = try #require(sema.symbols.functionSignature(for: symbol))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)) else {
                        Issue.record("Expected an array class receiver for \(symbol)")
                        continue
                    }
                    result.insert(receiver.classSymbol)
                }
                return result
            }

            let intArraySymbol = try #require(
                sema.symbols.lookupAll(fqName: [kotlin, ctx.interner.intern("IntArray")]).first
            )
            let genericArraySymbol = try #require(
                sema.symbols.lookupAll(fqName: [kotlin, ctx.interner.intern("Array")]).first
            )

            for (owner, expectedReceiver) in [
                ("PrimitiveArrays", intArraySymbol),
                ("GenericArrays", genericArraySymbol),
            ] {
                for (method, extensionName) in [("hashCode", "contentHashCode"), ("toString", "contentToString")] {
                    let function = try syntheticMethod(owner: owner, method: method)
                    let extensionSymbols = arrayExtensionCalls(in: function, member: extensionName)
                    #expect(extensionSymbols.count == 2, "\(owner).\(method) must route both nullable and non-null arrays")
                    #expect(try receiverClassSymbols(of: extensionSymbols) == [expectedReceiver])
                }
            }

            let annotationHashCalls = calls(in: try syntheticMethod(owner: "AnnotationArrays", method: "hashCode"))
            #expect(annotationHashCalls.filter { $0.callee == "__kk_array_contentDeepHashCode" }.count == 2)
            #expect(arrayExtensionCalls(
                in: try syntheticMethod(owner: "AnnotationArrays", method: "hashCode"),
                member: "contentHashCode"
            ).isEmpty)

            let annotationToStringCalls = calls(in: try syntheticMethod(owner: "AnnotationArrays", method: "toString"))
            #expect(annotationToStringCalls.filter { $0.callee == "__kk_array_contentDeepToString" }.count == 2)
            #expect(annotationToStringCalls.filter { $0.callee == "__kk_annotation_proxy_array_to_string" }.count == 2)
            #expect(arrayExtensionCalls(
                in: try syntheticMethod(owner: "AnnotationArrays", method: "toString"),
                member: "contentToString"
            ).isEmpty)
        }
    }
}
#endif
