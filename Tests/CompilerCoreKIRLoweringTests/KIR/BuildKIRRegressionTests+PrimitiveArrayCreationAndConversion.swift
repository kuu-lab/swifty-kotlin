#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {

    private static let _sharedPrimitiveArrayCtx = Result<CompilationContext, any Error> {
        let sources: [String] = [
            """
            package sample0
            fun make0() = intArrayOf(1, 2, 3)
            fun main0(): Int {
                val arr = make0()
                return arr.size
            }
            """,
            """
            package sample2
            fun make2() = charArrayOf('a', 'b', 'c')
            fun main2(): Int {
                val arr = make2()
                return arr.size
            }
            """,
            """
            package sample3
            fun make3() = IntArray(3) { it * 2 }
            fun main3(): Int {
                val arr = make3()
                return arr.size
            }
            """,
            """
            package sample4
            fun make4() = ByteArray(4) { (it + 1).toByte() }
            fun main4(): Int {
                val arr = make4()
                return arr.size
            }
            """,
            """
            package sample5
            fun make5() = ByteArray(8)
            fun main5(): Int {
                val arr = make5()
                return arr.size
            }
            """,
            """
            package sample6
            fun make6() = IntArray(3)
            fun main6(): Int {
                val arr = make6()
                return arr.size
            }
            """,
            """
            package sample7
            fun make7(list: List<Int>) = list.toIntArray()
            fun main7(): Int {
                val arr = make7(listOf(10, 20, 30))
                return arr.size
            }
            """,
            """
            package sample8
            fun make8(list: List<UInt>) = list.toUIntArray()
            fun main8(): Int {
                val arr = make8(listOf(1u, 4000000000u))
                return arr.size
            }
            """,
            """
            package sample9
            fun make9(arr: IntArray) = arr.toList()
            fun main9(): Int {
                val list = make9(intArrayOf(1, 2))
                return list.size
            }
            """,
            """
            package sample10
            fun make10() = UIntArray(3)
            fun main10(): Int {
                val arr = make10()
                return arr.size
            }
            """,
            """
            package sample11
            fun make11() = ULongArray(3)
            fun main11(): Int {
                val arr = make11()
                return arr.size
            }
            """,
            """
            package sample12
            fun make12() = BooleanArray(4) { it % 2 == 0 }
            fun main12(): Int {
                val arr = make12()
                return arr.size
            }
            """,
            """
            package sample13
            fun make13() = DoubleArray(4) { it.toDouble() + 0.5 }
            fun main13(): Int {
                val arr = make13()
                return arr.size
            }
            """,
            """
            package sample14
            fun make14() = DoubleArray(3)
            fun main14(): Int {
                val arr = make14()
                return arr.size
            }
            """,
            """
            package sample15
            fun make15() = uintArrayOf(1u, 4000000000u)
            """
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: true)
        try runToLowering(ctx)
        return ctx
    }

    private func sharedPrimitiveArrayCtx() throws -> CompilationContext {
        try Self._sharedPrimitiveArrayCtx.get()
    }

    @Test
    func testIntArrayOfFactoryDoesNotLeaveAnUnresolvedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make0", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !(callNames.contains("intArrayOf")),
            "intArrayOf call should have been rewritten; got: \(callNames)"
        )
        try expectResolvedKIRCallTargets(in: makeBody, context: ctx)
    }

    @Test
    func testCharArrayOfFactoryUsesSourceBackedInlinePath() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make2", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arrayOf)),
            "source-backed charArrayOf must not lower to kk_array_of; got: \(callNames)"
        )
        #expect(
            !callNames.contains("charArrayOf"),
            "inline charArrayOf should not remain as a call in KIR; got: \(callNames)"
        )
        #expect(
            !callNames.contains(runtimeCallee(.boxChar)),
            "primitive Char elements should not be boxed; got: \(callNames)"
        )
        #expect(
            !callNames.contains(runtimeCallee(.arrayToList)),
            "inline charArrayOf should not route through List varargs; got: \(callNames)"
        )
        try expectResolvedKIRCallTargets(in: makeBody, context: ctx)
    }

    @Test
    func intArrayLambdaConstructorDoesNotLeaveUnresolvedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make3", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)


    }

    @Test
    func byteArrayLambdaConstructorDoesNotLeaveUnresolvedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make4", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains("ByteArray"),
            "source-backed ByteArray(n) { init } must not remain as a direct call; got: \(callNames)"
        )
    }

    @Test
    func byteArraySizeOnlyConstructorDoesNotEmitElementStores() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make5", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arraySet)),
            "ByteArray(n) (size-only) must not emit a fill loop; got: \(callNames)"
        )
        #expect(
            !callNames.contains("ByteArray"),
            "ByteArray(n) (size-only) must not fall through to an unresolved 'ByteArray' call; got: \(callNames)"
        )
    }

    @Test
    func intArraySizeOnlyConstructorDoesNotEmitElementStores() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make6", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arraySet)),
            "IntArray(n) (size-only) must not emit a fill loop; got: \(callNames)"
        )
        #expect(
            !callNames.contains("IntArray"),
            "IntArray(n) (size-only) must not fall through to an unresolved 'IntArray' call; got: \(callNames)"
        )
    }

    @Test
    func uintArraySizeOnlyConstructorDoesNotEmitElementStores() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make10", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arraySet)),
            "UIntArray(n) (size-only) must not emit a fill loop; got: \(callNames)"
        )
        #expect(
            !callNames.contains("UIntArray"),
            "UIntArray(n) (size-only) must not fall through to an unresolved 'UIntArray' call; got: \(callNames)"
        )
    }

    @Test
    func ulongArraySizeOnlyConstructorDoesNotEmitElementStores() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make11", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arraySet)),
            "ULongArray(n) (size-only) must not emit a fill loop; got: \(callNames)"
        )
        #expect(
            !callNames.contains("ULongArray"),
            "ULongArray(n) (size-only) must not fall through to an unresolved 'ULongArray' call; got: \(callNames)"
        )
    }

    @Test
    func booleanArrayLambdaConstructorDoesNotLeaveUnresolvedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make12", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains("BooleanArray"),
            "BooleanArray(n) { init } must not remain as an unresolved call; got: \(callNames)"
        )

    }

    @Test
    func doubleArrayLambdaConstructorDoesNotLeaveUnresolvedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make13", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains("DoubleArray"),
            "source-backed DoubleArray(n) { init } must not remain an unresolved call; got: \(callNames)"
        )
    }

    @Test
    func doubleArraySizeOnlyConstructorDoesNotEmitElementStores() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make14", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(
            !callNames.contains(runtimeCallee(.arraySet)),
            "DoubleArray(n) (size-only) must not emit a fill loop; got: \(callNames)"
        )
        #expect(
            !callNames.contains("DoubleArray"),
            "DoubleArray(n) (size-only) must not fall through to an unresolved call; got: \(callNames)"
        )
    }

    @Test
    func testUIntArrayOfFactoryLowersToSourceBackedPrimitiveArrayPath() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let makeBody = try findKIRFunctionBody(named: "make15", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: makeBody, interner: ctx.interner)

        #expect(!callNames.contains(runtimeCallee(.arrayOf)), "source-backed uintArrayOf must not use the generic array bridge; got: \(callNames)")
        #expect(!callNames.contains("uintArrayOf"), "inline uintArrayOf should not remain as a call in KIR; got: \(callNames)")
        #expect(!callNames.contains(runtimeCallee(.boxInt)), "primitive UInt elements should not be boxed; got: \(callNames)")
    }

    @Test
    func testListToIntArrayLowersToSourceBackedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let convertBody = try findKIRFunctionBody(named: "make7", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: convertBody, interner: ctx.interner)

        #expect(
            callNames == ["toIntArray"],
            "List<Int>.toIntArray() must lower to a single call of the bundled declaration; got: \(callNames)"
        )

        let calleeSymbol = try #require(convertBody.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  callee == KnownCompilerNames(interner: ctx.interner).toIntArray
            else { return nil }
            return symbol
        }.first)
        #expect(ctx.sema?.symbols.externalLinkName(for: calleeSymbol) == nil)
    }

    @Test
    func testListToUIntArrayLowersToSourceBackedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let convertBody = try findKIRFunctionBody(named: "make8", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: convertBody, interner: ctx.interner)

        #expect(
            callNames == ["toUIntArray"],
            "List<UInt>.toUIntArray() must lower to a single call of the bundled declaration; got: \(callNames)"
        )

        let calleeSymbol = try #require(convertBody.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  callee == KnownCompilerNames(interner: ctx.interner).toUIntArray
            else { return nil }
            return symbol
        }.first)
        #expect(ctx.sema?.symbols.externalLinkName(for: calleeSymbol) == nil)
    }

    @Test
    func testIntArrayToListLowersToSourceBackedCall() throws {
        let ctx = try sharedPrimitiveArrayCtx()
        let module = try #require(ctx.kir)
        let convertBody = try findKIRFunctionBody(named: "make9", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: convertBody, interner: ctx.interner)

        #expect(
            callNames == ["toList"],
            "IntArray.toList() must remain a call to the bundled source declaration; got: \(callNames)"
        )
        #expect(
            convertBody.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                      callee == KnownCompilerNames(interner: ctx.interner).toList
                else { return nil }
                return symbol
            }.contains(where: { symbol in
                ctx.sema?.symbols.isSourceBackedSymbol(symbol) == true
                    && ctx.sema?.symbols.externalLinkName(for: symbol) == nil
            }),
            "IntArray.toList() must resolve to source-backed Kotlin code; got: \(callNames)"
        )
    }

    @Test(arguments: ["Long", "UInt", "Byte"])
    func selectedNullablePrimitiveExtensionIsNotAnIntrinsicConversion(receiver: String) throws {
        let (member, result, constant) = switch receiver {
        case "Long": ("toInt", "Int", "42")
        case "UInt": ("toLong", "Long", "73L")
        default: ("toShort", "Short", "123.toShort()")
        }
        let ctx = try kirContext(from: """
            package probe
            fun \(receiver)?.\(member)():\(result) = \(constant)
            fun custom(x:\(receiver)?):\(result) = x.\(member)()
            fun ordinary(x:\(receiver)):\(result) = x.\(member)()
            fun safe(x:\(receiver)?):\(result)? = x?.\(member)()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let expression = try #require(topLevelExpressionBodyExprID(named: "custom", ast: ast, interner: ctx.interner))
        let selected = try #require(sema.bindings.callBinding(for: expression)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(selected))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", member])
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        let receiverType = try #require(signature.receiverType)
        #expect(sema.types.nullability(of: receiverType) == .nullable)
        #expect(sema.symbols.isSourceBackedSymbol(selected))
        let custom = try findKIRFunctionBody(named: "custom", in: module, interner: ctx.interner)
        #expect(custom.contains { instruction in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == selected && arguments.count == 1
        })
        for name in ["ordinary", "safe"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(!body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == selected
            })
        }
        let safe = try findKIRFunctionBody(named: "safe", in: module, interner: ctx.interner)
        #expect(safe.contains { if case .jumpIfNotNull = $0 { return true }; return false })
    }

    @Test(arguments: [false, true])
    func selectedSameResultUnsignedExtensionsKeepTheirCalls(bundled: Bool) throws {
        let cases = ["Byte", "Short"].flatMap { receiver in
            ["UInt", "ULong", "UByte", "UShort"].map { result in (receiver, result) }
        }
        let source = cases.enumerated().map { index, row in
            let (receiver, result) = row
            let name = "to\(result)"
            let value = result == "ULong" ? "7UL" : "7u"
            return """
            fun \(receiver).\(name)(): \(result) = \(value)
            fun direct\(index)(x: \(receiver)): \(result) = x.\(name)()
            fun safe\(index)(x: \(receiver)?): \(result)? = x?.\(name)()
            fun \(receiver).implicit\(index)(): \(result) = \(name)()
            """
        }.joined(separator: "\n")
        let files = bundled ? ["kotlin/internal/Annotations.kt", "native/SmallSignedConversions.kt"] : []
        let ctx = try kirContext(from: source, bundledStdlibFiles: files)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (index, row) in cases.enumerated() {
            let (receiver, result) = row
            let name = ctx.interner.intern("to\(result)")
            let selected = try #require(sema.symbols.lookupAll(fqName: [name]).first { symbol in
                guard let type = sema.symbols.functionSignature(for: symbol)?.receiverType else { return false }
                return sema.types.renderType(type) == receiver
            })
            for form in ["direct", "safe", "implicit"] {
                let body = try findKIRFunctionBody(named: "\(form)\(index)", in: module, interner: ctx.interner)
                let ordinaryCalls = body.filter {
                    guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                    return symbol == selected
                }
                #expect(ordinaryCalls.count == 1, "\(receiver).to\(result) must invoke the selected lexical body (\(form))")
                if form == "safe" {
                    #expect(body.contains { if case .jumpIfNotNull = $0 { return true }; return false })
                }
            }
        }
    }

}

extension AtomicArrayInitializerEvaluationTests {
    @Test(arguments: ["Int", "Long"], [false, true])
    func bareComputedSizeUsesSelectedCallResultBeforeFactory(kind: String, captured: Bool) throws {
        let value = kind == "Int" ? (captured ? "size" : "1") : (captured ? "4294967297L + size" : "4294967297L")
        let factoryBody = "trace = trace * 10 + 2; \(captured ? "size = 9; " : "")return { i -> trace = trace * 10 + 3; i + \(value) }"
        let producer = "trace = trace * 10 + 1; return \(captured ? "size" : "n")"
        let helpers = captured
            ? "var size = n; fun readSize(): Int { \(producer) }; fun factory(): (Int) -> \(kind) { \(factoryBody) }"
            : ""
        let ctx = try kirContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.Atomic\(kind)Array
            private var trace = 0
            \(captured ? "" : "fun sizeProducer(n: Int): Int { \(producer) }; fun initializer(): (Int) -> \(kind) { \(factoryBody) }")
            fun computed(n: Int): Atomic\(kind)Array {
                \(helpers)
                return Atomic\(kind)Array(\(captured ? "readSize(), factory()" : "sizeProducer(n), initializer()"))
            }
            """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema), ast = try #require(ctx.ast), module = try #require(ctx.kir)
        let marker: StdlibSpecialCallKind = kind == "Int" ? .atomicIntArrayFactory : .atomicLongArrayFactory
        let call = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            sema.bindings.stdlibSpecialCallKind(for: $0) == marker
        })
        guard case let .call(_, _, args, _)? = ast.arena.expr(call), args.count == 2 else {
            Issue.record("Expected two positional arguments"); return
        }
        #expect(args.allSatisfy { $0.label == nil && !$0.isSpread })
        let producerSymbol = try #require(sema.bindings.callBinding(for: args[0].expr)?.chosenCallee)
        let factorySymbol = try #require(sema.bindings.callBinding(for: args[1].expr)?.chosenCallee)
        #expect(sema.symbols.isSourceBackedSymbol(producerSymbol) && sema.symbols.isSourceBackedSymbol(factorySymbol))
        #expect(sema.bindings.exprTypes[args[0].expr] == sema.types.intType)
        let body = try findKIRFunctionBody(named: "computed", in: module, interner: ctx.interner)
        func indices(symbol: SymbolID? = nil, link: String? = nil) -> [Int] {
            body.indices.filter { i in
                guard case let .call(callee, name, _, _, _, _, _, _) = body[i] else { return false }
                return symbol.map { callee == $0 } ?? (ctx.interner.resolve(name) == link)
            }
        }
        let sizes = indices(symbol: producerSymbol), factories = indices(symbol: factorySymbol)
        let invokes = indices(link: "kk_function_invoke")
        try #require(sizes.count == 1 && factories.count == 1 && invokes.count == 1)
        let allocation = try #require(indices(link: "kk_atomic_\(kind.lowercased())_array_create").first)
        let comparison = try #require(indices(link: "kk_op_lt").first)
        let gate = try #require(body.firstIndex { if case .jumpIfEqual = $0 { return true }; return false })
        let store = try #require(indices(link: "__kk_atomic_\(kind.lowercased())_array_store").first)
        #expect(sizes[0] < factories[0] && factories[0] < allocation)
        #expect(allocation < comparison && comparison < gate && gate < invokes[0] && invokes[0] < store)
        guard case let .call(_, _, sizeArgs, size?, _, _, _, _) = body[sizes[0]],
              case let .call(_, _, factoryArgs, action?, _, _, _, _) = body[factories[0]],
              case let .call(_, _, allocationArgs, array?, _, _, _, _) = body[allocation],
              case let .call(_, _, comparisonArgs, _, _, _, _, _) = body[comparison],
              case let .call(_, _, invokeArgs, element?, _, _, _, _) = body[invokes[0]],
              case let .call(_, _, storeArgs, _, _, _, _, _) = body[store] else { Issue.record("Expected call operands"); return }
        #expect(module.arena.exprType(size) == sema.types.intType)
        #expect(allocationArgs == [size] && comparisonArgs.last == size)
        #expect(invokeArgs.first == action && storeArgs.first == array && storeArgs.last == element)
        #expect(module.arena.exprType(element) == (kind == "Int" ? sema.types.intType : sema.types.longType))
        #expect(captured ? (sizeArgs.count == 1 && sizeArgs == factoryArgs) : factoryArgs.isEmpty)
    }
}
#endif
