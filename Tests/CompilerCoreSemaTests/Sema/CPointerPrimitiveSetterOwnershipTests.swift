@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CPointerPrimitiveSetterOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func allConcreteSettersKeepReceiverParameterAndABI(mode: NativeStdlibOwnershipMode) throws {
        let rows: [(element: String, value: String, link: String, generic: Bool)] = [
            ("BooleanVarOf", "Boolean", "bool", true), ("ByteVarOf", "Byte", "byte", true),
            ("ShortVar", "Short", "short", false), ("IntVar", "Int", "int", false),
            ("LongVar", "Long", "long", false), ("UByteVar", "UByte", "ubyte", false),
            ("UShortVar", "UShort", "ushort", false), ("UIntVar", "UInt", "uint", false),
            ("ULongVar", "ULong", "ulong", false), ("FloatVar", "Float", "float", false),
            ("DoubleVar", "Double", "double", false),
        ]
        let snippets = rows.flatMap { row in
            ["Int", "Long"].map { index in
                let element = row.element + (row.generic ? "<\(row.value)>" : "")
                return "fun put\(row.value)\(index)(p: CPointer<\(element)>, i: \(index), v: \(row.value)) { p.set(index = i, value = v) }"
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
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let calls = memberCallExprIDs(named: "set", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 22)
        let primitive: [String: TypeID] = [
            "Boolean": types.booleanType, "Byte": types.byteType, "Short": types.shortType,
            "Int": types.intType, "Long": types.longType, "UByte": types.ubyteType,
            "UShort": types.ushortType, "UInt": types.uintType, "ULong": types.ulongType,
            "Float": types.floatType, "Double": types.doubleType,
        ]
        for row in rows {
            let value = try #require(primitive[row.value])
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(row.element)"))
            let elementType = types.make(.classType(ClassType(
                classSymbol: element, args: row.generic ? [.invariant(value)] : [], nullability: .nonNull
            )))
            let receiverType = types.make(.classType(ClassType(
                classSymbol: pointer, args: [.invariant(elementType)], nullability: .nonNull
            )))
            for index in [types.intType, types.longType] {
                let exact = calls.filter { id in
                    guard case let .memberCall(receiver, _, _, args, _)? = ast.arena.expr(id),
                          args.count == 2 else { return false }
                    return sema.bindings.exprType(for: receiver) == receiverType
                        && sema.bindings.exprType(for: args[0].expr) == index
                }
                #expect(exact.count == 1)
                let call = try #require(exact.first)
                let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let declaration = try #require(symbols.symbol(callee))
                let signature = try #require(symbols.functionSignature(for: callee))
                #expect(mode.matchesOrigin(of: callee, in: ctx))
                #expect(declaration.flags.contains(.operatorFunction))
                #expect(symbols.externalLinkName(for: callee) == "kk_cpointer_set_\(row.link)")
                #expect(signature.receiverType == receiverType)
                #expect(signature.parameterTypes == [index, value])
                #expect(signature.returnType == types.unitType)
                #expect(!signature.canThrow)
                #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name } ==
                    ["index", "value"].map(ctx.interner.intern))
            }
        }
    }

    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func indexedNarrowLiteralsKeepTypedSetterABI(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun put(b: CPointer<ByteVar>, s: CPointer<ShortVar>) {
                b[0] = 65
                b[1] = -1
                b[0L] = -128
                b[1L] = 127
                s[0] = -30000
                s[1] = 123
                s[0L] = -32768
                s[1L] = 32767
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let types = sema.types
        let expected: [(TypeID, TypeID, String)] = [
            (types.intType, types.byteType, "kk_cpointer_set_byte"),
            (types.intType, types.byteType, "kk_cpointer_set_byte"),
            (types.longType, types.byteType, "kk_cpointer_set_byte"),
            (types.longType, types.byteType, "kk_cpointer_set_byte"),
            (types.intType, types.shortType, "kk_cpointer_set_short"),
            (types.intType, types.shortType, "kk_cpointer_set_short"),
            (types.longType, types.shortType, "kk_cpointer_set_short"),
            (types.longType, types.shortType, "kk_cpointer_set_short"),
        ]
        let assignments = ast.arena.exprs.indices.compactMap { index -> (ExprID, ExprID, Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .indexedAssign(_, _, value, range)? = ast.arena.expr(id)
            else { return nil }
            return (id, value, range.start.offset)
        }.sorted { $0.2 < $1.2 }
        try #require(assignments.count == expected.count)
        for ((id, value, _), (indexType, valueType, link)) in zip(assignments, expected) {
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes == [indexType, valueType])
            #expect(signature.returnType == types.unitType)
            #expect(sema.symbols.externalLinkName(for: chosen) == link)
            #expect(!signature.canThrow)
            #expect(sema.bindings.exprType(for: value) == valueType)
        }
    }

    @Test(arguments: [false, true])
    func wrongTypedValueOrIndexIsRejected(includeStdlib: Bool) throws {
        for signature in [
            "fun bad(p: CPointer<IntVar>, v: Boolean) { p.set(index = 0, value = v) }",
            "fun bad(p: CPointer<IntVar>, i: Boolean) { p.set(index = i, value = 1) }",
        ] {
            let path = "/virtual/invalid-pointer-set.kt"
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: includeStdlib,
                allowDefaultStdlibLibrary: false)
            _ = ctx.sourceManager.addFile(path: path, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
                import kotlinx.cinterop.*
                \(signature)
                """.utf8))
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected rejection: \(signature)")
        }
    }
}
