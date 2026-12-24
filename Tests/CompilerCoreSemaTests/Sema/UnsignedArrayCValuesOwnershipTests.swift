@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct UnsignedArrayCValuesOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func unsignedArraysRetainDistinctConcreteLinkedOverloads(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
            import kotlinx.cinterop.*
            fun uints(values: UIntArray): CValues<UIntVar> = values.toCValues()
            fun ulongs(values: ULongArray): CValues<ULongVar> = values.toCValues()
            fun ubytes(values: UByteArray): CValues<UByteVar> = values.toCValues()
            fun bytes(values: ByteArray): CValues<ByteVar> = values.toCValues()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let calls = memberCallExprIDs(named: "toCValues", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        let rows = [
            ("UIntArray", "UIntVar", "kk_uIntArray_toCValues"),
            ("ULongArray", "ULongVar", "kk_uLongArray_toCValues"),
            ("UByteArray", "UByteVar", "kk_uByteArray_toCValues"),
        ]
        let cValuesSymbol = try #require(ctx.symbol("kotlinx.cinterop.CValues"))
        for (array, element, link) in rows {
            let arraySymbol = try #require(symbols.lookupNominal(fqName: ["kotlin", array].map(ctx.interner.intern)))
            let elementSymbol = try #require(ctx.symbol("kotlinx.cinterop.\(element)"))
            let receiverType = sema.types.make(.classType(ClassType(
                classSymbol: arraySymbol, args: [], nullability: .nonNull
            )))
            let elementType = sema.types.make(.classType(ClassType(
                classSymbol: elementSymbol, args: [], nullability: .nonNull
            )))
            let expectedResult = sema.types.make(.classType(ClassType(
                classSymbol: cValuesSymbol, args: [.invariant(elementType)], nullability: .nonNull
            )))
            let exactCalls = calls.filter { id in
                guard case let .memberCall(receiver, _, _, _, _)? = ast.arena.expr(id) else { return false }
                return sema.bindings.exprType(for: receiver) == receiverType
            }
            #expect(exactCalls.count == 1)
            let call = try #require(exactCalls.first)
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(symbols.externalLinkName(for: callee) == link)
            #expect(signature.receiverType == receiverType)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == expectedResult)
            #expect(!signature.canThrow)
        }
        // The pre-existing signed ByteArray route is not claimed by any new
        // same-name zero-argument source declaration.
        let byteCallees = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
            .filter { symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues" }
        #expect(byteCallees.count == 1)
    }

    @Test(arguments: [false, true])
    func unrelatedReceiverAndWrongElementTypeAreRejected(includeStdlib: Bool) throws {
        let invalid = [
            "fun bad(values: String) = values.toCValues()",
            "fun bad(values: UIntArray): CValues<ULongVar> = values.toCValues()",
        ]
        for source in invalid {
            let path = "/virtual/invalid-cvalues.kt"
            let ctx = makeCompilationContext(
                inputs: [path], includeStdlib: includeStdlib,
                allowDefaultStdlibLibrary: false
            )
            _ = ctx.sourceManager.addFile(path: path, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
                import kotlinx.cinterop.*
                \(source)
                """.utf8))
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected rejection: \(source)")
        }
    }
}
