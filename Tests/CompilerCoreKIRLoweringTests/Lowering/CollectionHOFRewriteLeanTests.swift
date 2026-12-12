#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionHOFRewriteLeanTests {
    @Test
    func leanPlanClassifiesArrayAndTrackedListReceivers() {
        let listZip = LeanCollectionHOFRewritePlanner.plan(
            operation: .zip,
            argumentCount: 2,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: false,
            hasThrownResult: false
        )
        let arrayZip = LeanCollectionHOFRewritePlanner.plan(
            operation: .zip,
            argumentCount: 2,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: true,
            hasResult: true,
            canThrow: false,
            hasThrownResult: false
        )
        let unknownReceiver = LeanCollectionHOFRewritePlanner.plan(
            operation: .zip,
            argumentCount: 2,
            receiverIsTrackedList: false,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: false,
            hasThrownResult: false
        )

        #expect(listZip.rewrite == .zip)
        #expect(listZip.otherArgumentIndex == 1)
        #expect(listZip.tracksListResult)
        #expect(arrayZip.rewrite == .none)
        #expect(unknownReceiver.rewrite == .none)
    }

    @Test
    func leanPlanSelectsTransformEnvironmentExceptionAndResultPolicies() {
        let zipTransform = LeanCollectionHOFRewritePlanner.plan(
            operation: .zip,
            argumentCount: 3,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: true,
            hasThrownResult: true
        )
        let nextTransform = LeanCollectionHOFRewritePlanner.plan(
            operation: .zipWithNext,
            argumentCount: 3,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: true,
            hasThrownResult: true
        )
        let nextTransformWithoutEnvironment = LeanCollectionHOFRewritePlanner.plan(
            operation: .zipWithNext,
            argumentCount: 2,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: true,
            hasThrownResult: true
        )
        let unzip = LeanCollectionHOFRewritePlanner.plan(
            operation: .unzip,
            argumentCount: 1,
            receiverIsTrackedList: true,
            otherIsGenericKotlinArray: false,
            hasResult: true,
            canThrow: false,
            hasThrownResult: false
        )

        #expect(zipTransform.rewrite == .zipTransform)
        #expect(zipTransform.transformArgumentIndex == 2)
        #expect(zipTransform.environmentArgumentIndex == nil)
        #expect(zipTransform.synthesizeEnvironment)
        #expect(zipTransform.canThrow)
        #expect(zipTransform.forwardsThrownResult)
        #expect(zipTransform.tracksListResult)
        #expect(zipTransform.copiesResult)

        #expect(nextTransform.rewrite == .zipWithNextTransform)
        #expect(nextTransform.transformArgumentIndex == 1)
        #expect(nextTransform.environmentArgumentIndex == 2)
        #expect(!nextTransform.synthesizeEnvironment)
        #expect(nextTransform.canThrow)
        #expect(nextTransform.forwardsThrownResult)
        #expect(nextTransform.tracksListResult)
        #expect(nextTransformWithoutEnvironment.synthesizeEnvironment)
        #expect(nextTransformWithoutEnvironment.transformArgumentIndex == 1)
        #expect(nextTransformWithoutEnvironment.forwardsThrownResult)

        #expect(unzip.rewrite == .unzip)
        #expect(!unzip.tracksListResult)
        #expect(unzip.copiesResult)
    }

    @Test
    func collectionLoweringUsesLeanPlansForZipFamilyCalls() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            values.zip(listOf("a", "b"))
            values.zip(arrayOf("x", "y"))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let stdlibLibraryPath = ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "CollectionHOFRewriteLean",
                emit: .kirDump,
                includeStdlib: true,
                stdlibLibraryPath: stdlibLibraryPath
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

            let module = try runCollectionLiteralPassOnly(ctx)
            let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> (String, [KIRExprID], Bool, KIRExprID?)? in
                switch instruction {
                case let .call(_, callee, arguments, _, canThrow, thrownResult, _, _):
                    return (ctx.interner.resolve(callee), arguments, canThrow, thrownResult)
                case let .virtualCall(_, callee, _, arguments, _, canThrow, thrownResult, _):
                    return (ctx.interner.resolve(callee), arguments, canThrow, thrownResult)
                default:
                    return nil
                }
            }
            let names = calls.map(\.0)

            #expect(names.filter { $0 == "__kk_list_zip" }.count == 1, "KIR callees: \(names)")
            #expect(calls.first { $0.0 == "__kk_list_zip" }?.2 == false)
            #expect(names.contains { $0.contains("zip") && $0 != "__kk_list_zip" })
        }
    }

    @Test
    func directCallLoweringUsesLeanPlansForTransformsAndTrackedResults() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(interner: interner, sema: sema, diagnostics: diagnostics)

        func nominalType(_ name: String, path: [String]) -> TypeID {
            let symbol = symbols.define(
                kind: .interface,
                name: interner.intern(name),
                fqName: path.map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
            return types.make(.classType(ClassType(classSymbol: symbol)))
        }

        let listType = nominalType("List", path: ["kotlin", "collections", "List"])
        let arrayType = nominalType("Array", path: ["kotlin", "Array"])
        let arena = KIRArena()
        func temporary(_ id: Int32, type: TypeID? = nil) -> KIRExprID {
            arena.appendExpr(.temporary(id), type: type)
        }

        let list = temporary(0, type: listType)
        let otherList = temporary(1, type: listType)
        let otherArray = temporary(2, type: arrayType)
        let transform = temporary(3)
        let environment = temporary(4)
        let plainZipResult = temporary(5, type: listType)
        let zipTransformResult = temporary(6, type: listType)
        let zipCapturedResult = temporary(7, type: listType)
        let nextResult = temporary(8, type: listType)
        let nextTransformResult = temporary(9, type: listType)
        let nextCapturedResult = temporary(10, type: listType)
        let chainedResult = temporary(11, type: listType)
        let zipThrown = temporary(12, type: types.anyType)
        let zipCapturedThrown = temporary(13, type: types.anyType)
        let nextThrown = temporary(14, type: types.anyType)
        let nextCapturedThrown = temporary(15, type: types.anyType)
        let genericArrayResult = temporary(16, type: listType)
        let genericArrayTransformResult = temporary(17, type: listType)
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(callee: interner.intern("zip"), arguments: [list, otherList], result: plainZipResult, canThrow: false),
                .call(callee: interner.intern("zip"), arguments: [list, otherList, transform], result: zipTransformResult, canThrow: true, thrownResult: zipThrown),
                .call(callee: interner.intern("zip"), arguments: [list, otherList, transform, environment], result: zipCapturedResult, canThrow: true, thrownResult: zipCapturedThrown),
                .call(callee: interner.intern("zip"), arguments: [zipTransformResult, otherList], result: chainedResult, canThrow: false),
                .call(callee: interner.intern("zipWithNext"), arguments: [list], result: nextResult, canThrow: false),
                .call(callee: interner.intern("zipWithNext"), arguments: [list, transform], result: nextTransformResult, canThrow: true, thrownResult: nextThrown),
                .call(callee: interner.intern("zipWithNext"), arguments: [list, transform, environment], result: nextCapturedResult, canThrow: true, thrownResult: nextCapturedThrown),
                .call(callee: interner.intern("zip"), arguments: [list, otherArray], result: genericArrayResult, canThrow: false),
                .call(callee: interner.intern("zip"), arguments: [list, otherArray, transform], result: genericArrayTransformResult, canThrow: true, thrownResult: zipThrown),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        let lowered = try #require(module.arena.decl(declID)?.function)
        let calls = lowered.body.compactMap { instruction -> (String, [KIRExprID], Bool, KIRExprID?)? in
            guard case let .call(_, callee, arguments, _, canThrow, thrownResult, _, _) = instruction else {
                return nil
            }
            return (interner.resolve(callee), arguments, canThrow, thrownResult)
        }
        #expect(calls.filter { $0.0 == "__kk_list_zip" }.count == 2)
        #expect(calls.filter { $0.0 == "__kk_list_zip_transform" }.count == 2)
        #expect(calls.filter { $0.0 == "__kk_list_zipWithNext" }.count == 1)
        #expect(calls.filter { $0.0 == "__kk_list_zipWithNextTransform" }.count == 2)
        #expect(calls.filter { $0.0 == "zip" }.count == 2)
        #expect(calls.contains { $0.0 == "zip" && $0.1 == [list, otherArray] })
        #expect(calls.contains { $0.0 == "zip" && $0.1 == [list, otherArray, transform] })

        let zipTransforms = calls.filter { $0.0 == "__kk_list_zip_transform" }
        #expect(zipTransforms.allSatisfy { $0.2 && $0.3 != nil })
        #expect(zipTransforms.contains { $0.1.last == environment })
        let nextTransforms = calls.filter { $0.0 == "__kk_list_zipWithNextTransform" }
        #expect(nextTransforms.allSatisfy { $0.2 && $0.3 != nil })
        #expect(nextTransforms.contains { $0.1.last == environment })
        #expect(calls.contains { $0.0 == "__kk_list_zip" && $0.1.first == zipTransformResult })
        for copiedResult in [plainZipResult, zipTransformResult, zipCapturedResult, nextResult, nextTransformResult, nextCapturedResult] {
            #expect(lowered.body.contains {
                if case let .copy(_, to) = $0 { return to == copiedResult }
                return false
            })
        }
    }
}
#endif
