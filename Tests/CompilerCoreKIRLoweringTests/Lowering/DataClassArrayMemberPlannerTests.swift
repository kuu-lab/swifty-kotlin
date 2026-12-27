#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SyntheticDataMemberSelectionTests {
    @Test(arguments: [false, true])
    func syntheticDataMemberLookupKeepsFirstFlaggedDeclaration(existingToString: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let marker = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["pkg", "Marker"])
        var expected: [SymbolID] = []
        var preservedBody: [KIRInstruction] = []
        var preserved: SymbolID?
        for (name, flags, members) in [
            ("Data", SymbolFlags.dataType, ["copy", "hashCode", "toString", "equals"]),
            ("Value", SymbolFlags.valueType, ["toString", "equals", "hashCode"]),
        ] {
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", name], flags: flags)
            if flags.contains(.valueType) {
                fixture.symbols.setValueClassUnderlyingType(fixture.types.intType, for: owner)
                fixture.symbols.setDirectSupertypes([marker], for: owner)
            }
            _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
            for member in members {
                let path = ["pkg", name, member]
                let ordinary = defineSemanticSymbol(in: fixture, kind: .function, fqName: path)
                let selected = defineSemanticSymbol(in: fixture, kind: .function, fqName: path, flags: [.synthetic])
                let later = defineSemanticSymbol(in: fixture, kind: .function, fqName: path, flags: [.synthetic])
                try #require(Set([ordinary, selected, later]).count == 3)
                if existingToString && name == "Data" && member == "toString" {
                    preserved = selected
                    let text = fixture.interner.intern("existing")
                    let result = arena.appendExpr(.stringLiteral(text), type: fixture.types.stringType)
                    preservedBody = [.constValue(result: result, value: .stringLiteral(text)), .returnValue(result)]
                    let receiverType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
                    let receiver = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: path + ["self"])
                    fixture.symbols.setFunctionSignature(FunctionSignature(
                        receiverType: receiverType, parameterTypes: [], returnType: fixture.types.stringType
                    ), for: selected)
                    _ = arena.appendDecl(.function(KIRFunction(
                        symbol: selected, name: fixture.interner.intern(member),
                        params: [KIRParameter(symbol: receiver, type: receiverType)],
                        returnType: fixture.types.stringType, body: preservedBody, isSuspend: false, isInline: false
                    )))
                } else {
                    expected.append(selected)
                }
            }
        }
        let ordinaryOnly = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "OrdinaryOnly"], flags: [.dataType])
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: ordinaryOnly)))
        for member in ["copy", "hashCode", "toString", "equals"] {
            _ = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "OrdinaryOnly", member])
        }

        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(
            moduleName: "SyntheticMemberSelection", interner: fixture.interner, sema: fixture.sema
        ))
        let functions = arena.declarations.compactMap(\.function)
        if let preserved {
            #expect(functions.first?.symbol == preserved)
            #expect(functions.first?.body == preservedBody)
        }
        #expect(functions.map(\.symbol) == (preserved.map { [$0] } ?? []) + expected)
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
