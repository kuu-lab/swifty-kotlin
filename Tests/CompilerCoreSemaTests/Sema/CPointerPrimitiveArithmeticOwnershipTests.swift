@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerPrimitiveArithmeticOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func nullablePrimitiveArithmeticKeepsReceiverReturnAndABI(mode: NativeStdlibOwnershipMode) throws {
        let elementNames = [
            "BooleanVarOf<Boolean>", "ByteVarOf<Byte>", "ShortVar", "IntVar", "LongVar",
            "UByteVar", "UShortVar", "UIntVar", "ULongVar", "FloatVar", "DoubleVar",
        ]
        let snippets = elementNames.enumerated().flatMap { (n, element) in
            ["Int", "Long"].flatMap { index in
                let pointer = "CPointer<\(element)>?"
                return [
                    "fun named\(n)\(index)(p: \(pointer), i: \(index)): \(pointer) = p.plus(index = i)",
                    "fun operator\(n)\(index)(p: \(pointer), i: \(index)): \(pointer) = p + i",
                ]
            }
        }
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            \(snippets.joined(separator: "\n"))
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let types = sema.types
        let named = memberCallExprIDs(named: "plus", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let operators = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case .binary(op: .add, lhs: _, rhs: _, range: _) = expression else { return nil }
            let id = ExprID(rawValue: Int32(index))
            return isUserSourceExpr(id, in: ctx) ? id : nil
        }
        #expect(named.count == 22)
        #expect(operators.count == 22)
        var selected: [SymbolID: Int] = [:]
        for call in named + operators {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(symbols.symbol(callee))
            let signature = try #require(symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(declaration.flags.contains(.operatorFunction))
            #expect(symbols.externalLinkName(for: callee) == "kk_cpointer_plus")
            #expect(signature.returnType == receiver)
            #expect(types.makeNonNullable(receiver) != receiver)
            #expect(signature.parameterTypes == [types.intType] || signature.parameterTypes == [types.longType])
            #expect(!signature.canThrow)
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name } ==
                [ctx.interner.intern("index")])
            selected[callee, default: 0] += 1
        }
        #expect(selected.count == 22)
        #expect(selected.values.allSatisfy { $0 == 2 })
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func distinctNonNullBytePointerOverloadsRemainMoreSpecific(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun byteInt(p: CPointer<ByteVar>): CPointer<ByteVar> = p.plus(index = 1)
            fun byteLong(p: CPointer<ByteVar>): CPointer<ByteVar> = p.plus(index = 1L)
            fun ubyteInt(p: CPointer<UByteVar>): CPointer<UByteVar> = p.plus(index = 1)
            fun ubyteLong(p: CPointer<UByteVar>): CPointer<UByteVar> = p.plus(index = 1L)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "plus", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            #expect(signature.returnType == receiver)
            #expect(sema.types.makeNonNullable(receiver) == receiver)
            #expect(sema.symbols.externalLinkName(for: callee) != "kk_cpointer_plus")
        }
    }

    @Test(arguments: [false, true])
    func wrongNullablePointerIndexTypeIsRejected(includeStdlib: Bool) throws {
        let path = "/virtual/invalid-pointer-plus.kt"
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: includeStdlib,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun bad(p: CPointer<IntVar>?, i: Boolean) = p.plus(index = i)
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}
