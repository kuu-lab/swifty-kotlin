#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func dataClassArrayMemberPlanSelectsExactOverloadAndAnnotationRoute() {
        let arrayClass = SymbolID(rawValue: 101)
        let unrelatedClass = SymbolID(rawValue: 202)
        let otherArrayClass = SymbolID(rawValue: 303)

        let selected = LeanDataClassArrayMemberPlanner.authoritativeDecision(
            isAnnotationClass: false,
            isArrayLike: true,
            arrayClassSymbol: arrayClass,
            candidateReceiverClassSymbols: [unrelatedClass, arrayClass, arrayClass]
        )
        #expect(selected.route == .contentExtension)
        #expect(selected.candidateIndex == 1)

        let annotation = LeanDataClassArrayMemberPlanner.authoritativeDecision(
            isAnnotationClass: true,
            isArrayLike: true,
            arrayClassSymbol: arrayClass,
            candidateReceiverClassSymbols: [arrayClass]
        )
        #expect(annotation.route == .annotationArray)
        #expect(annotation.candidateIndex == UInt64.max)

        let missingOverload = LeanDataClassArrayMemberPlanner.authoritativeDecision(
            isAnnotationClass: false,
            isArrayLike: true,
            arrayClassSymbol: arrayClass,
            candidateReceiverClassSymbols: [otherArrayClass]
        )
        #expect(missingOverload.route == .fallback)
        #expect(missingOverload.candidateIndex == UInt64.max)

        let nonArray = LeanDataClassArrayMemberPlanner.authoritativeDecision(
            isAnnotationClass: false,
            isArrayLike: false,
            arrayClassSymbol: arrayClass,
            candidateReceiverClassSymbols: [arrayClass]
        )
        #expect(nonArray.route == .fallback)
        #expect(nonArray.candidateIndex == UInt64.max)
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
