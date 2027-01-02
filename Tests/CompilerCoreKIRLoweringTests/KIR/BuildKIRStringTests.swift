#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test(arguments: [("Any", ".", true), ("Any?", "?.", true), ("Int?", "?.", false)])
    func hashCodeThroughTheAnyBridgeKeepsTheThrownChannel(type: String, access: String, throwing: Bool) throws {
        let ctx = try kirContext(from: """
        fun probe(value: \(type)) = value\(access)hashCode()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let calls: [(String, Bool)] = body.compactMap { instruction in
            guard case let .call(_, callee, _, _, canThrow, _, _, _) = instruction else { return nil }
            let name = ctx.interner.resolve(callee)
            return name.contains("hashCode") ? (name, canThrow) : nil
        }
        #expect(calls.map(\.0) == [throwing ? "__kk_any_hashCode_throwing" : "kk_any_hashCode"])
        #expect(calls.map(\.1) == [throwing])
    }

    @Test(arguments: ["Int", "Int?", "Long", "Long?"])
    func integralMemberToStringUsesTheSameTaggedRendererAsInterpolation(_ type: String) throws {
        let nullable = type.hasSuffix("?")
        let ctx = try kirContext(from: """
        fun direct(value: \(type)): String\(nullable ? "?" : "") = value\(nullable ? "?" : "").toString()
        fun shared(value: \(type)): String = "$value"
        """, includeStdlib: false)
        let module = try #require(ctx.kir)

        func renderingCall(_ name: String) throws -> (InternedString, KIRExprID) {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls: [(InternedString, KIRExprID)] = body.compactMap { instruction in
                guard case let .call(_, callee, arguments, _, false, _, _, _) = instruction,
                      arguments.count == 2 else { return nil }
                return (callee, arguments[1])
            }
            try #require(calls.count == 1)
            return try #require(calls.first)
        }

        let direct = try renderingCall("direct")
        let shared = try renderingCall("shared")
        #expect(direct.0 == shared.0)
        let expectedTag: Int64 = type.hasPrefix("Int") ? 14 : (nullable ? 8 : 1)
        #expect(module.arena.expr(direct.1) == .intLiteral(expectedTag))
        #expect(module.arena.expr(shared.1) == .intLiteral(expectedTag))
        if nullable {
            let directBody = try findKIRFunctionBody(named: "direct", in: module, interner: ctx.interner)
            #expect(directBody.contains {
                if case .jumpIfNotNull = $0 { return true }
                return false
            })
            #expect(directBody.contains {
                if case .constValue(_, .null) = $0 { return true }
                return false
            })
        }
    }

    @Test
    func testCharSequenceAsFamilyRemainsSourceBacked() throws {
        let source = """
        fun iterable(value: CharSequence): Iterable<Char> = value.asIterable()
        fun sequence(value: CharSequence): Sequence<Char> = value.asSequence()
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (functionName, apiName) in [("iterable", "asIterable"), ("sequence", "asSequence")] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            let call = try #require(body.compactMap { instruction -> (SymbolID?, String)? in
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else {
                    return nil
                }
                return (symbol, ctx.interner.resolve(callee))
            }.first { $0.1 == apiName })
            let symbol = try #require(call.0)
            let declaration = try #require(sema.symbols.symbol(symbol))

            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(sema.symbols.externalLinkName(for: symbol) == nil)
            #expect(body.filter { instruction in
                if case .call = instruction { return true }
                if case .virtualCall = instruction { return true }
                return false
            }.count == 1, "Each conversion must make only its source-backed API call")
            try expectResolvedKIRCallTargets(in: body, context: ctx)
            #expect(declaration.fqName == [
                ctx.interner.intern("kotlin"),
                ctx.interner.intern("text"),
                ctx.interner.intern(apiName),
            ])
        }
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuildKIRUsesStringIncExtensionForPrefixIncrement() throws {
        let ctx = try semaContext(from: """
        operator fun String.inc(): String = "INC"
        fun useOperator(): String {
            var value = "ab"
            return ++value
        }
        """, includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let incrementExprID = try #require(ast.arena.exprs.indices.first(where: { index in
            let id = ExprID(rawValue: Int32(index))
            return isUserSourceExpr(id, in: ctx) && ast.arena.isIncrementDecrement(id)
        }).map { ExprID(rawValue: Int32($0)) })
        let binding = try #require(sema.bindings.callBindings[incrementExprID])
        let chosenSymbol = binding.chosenCallee
        #expect(sema.symbols.symbol(chosenSymbol)?.name == ctx.interner.intern("inc"))

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "useOperator", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == chosenSymbol
        })
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.stringConcatFlat)))
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuildKIRFoldsConstStringTemplateInObjectInitializer() throws {
        let ctx = try semaContext(from: """
        object A {
            const val a: String = "$"
            val bNonConst = "1234$a"
        }
        """, includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("A"))
        let property = try #require(ctx.symbol("A.bNonConst"))
        let storage = sema.symbols.backingFieldSymbol(for: property) ?? property
        let initializers = findAllKIRFunctions(in: module).filter { function in
            function.body.contains {
                if case let .storeGlobal(_, symbol) = $0 { return symbol == storage }
                return false
            }
        }
        try #require(initializers.count == 1)
        let initFunction = try #require(initializers.first)
        #expect(initFunction.body.contains {
            if case let .loadGlobal(_, symbol) = $0 { return symbol == owner }
            return false
        })
        let callees = extractCallees(from: initFunction.body, interner: ctx.interner)
        #expect(!callees.contains(runtimeCallee(.stringConcatFlat)))
        let stored = try #require(initFunction.body.compactMap { instruction -> KIRExprID? in
            if case let .storeGlobal(value, symbol) = instruction, symbol == storage { return value }
            return nil
        }.first)
        #expect(initFunction.body.contains { instruction in
            guard case let .constValue(result, .stringLiteral(text)) = instruction else { return false }
            return result == stored && ctx.interner.resolve(text) == "1234$"
        })
    }

    @Test func testBuildKIRNonConstStringFoldUsesRuntimeSemantics() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println("p " + (-0.0 == 0.0))
            println("a " + (0.0 / 0.0 == 0.0 / 0.0))
            println("t ${-0.0f == 0.0f}")
            println("v " + (1u + 2u))
            println("w " + (1uL + 2uL))
        }
        """, includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let mainFunction = try #require(
            findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "main" }
        )
        let literals = Set(mainFunction.body.compactMap { instruction -> String? in
            guard case let .constValue(_, value) = instruction,
                  case let .stringLiteral(text) = value
            else { return nil }
            return ctx.interner.resolve(text)
        })
        #expect(literals.isSuperset(of: ["p true", "a false", "t true"]), "\(literals)")
        #expect(literals.isDisjoint(with: ["p false", "a true", "t false", "v 12", "w 12"]), "\(literals)")
    }

}

extension BuildKIRRegressionTests {
    @Test func testUnicodeNormalizationAndCodePointCountResolveToBundledKotlinFunctions() throws {
        let source = """
        fun main() {
            val s = "e\\u0301abc"
            val nfc = s.normalize(NormalizationForms.NFC)
            val stable = nfc.isNormalized(NormalizationForms.NFC)
            val total = s.codePointCount()
            val from = s.codePointCount(1)
            val range = s.codePointCount(0, 2)
            println("$stable $total $from $range")
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = Set(extractCallees(from: body, interner: ctx.interner))

        for expected in ["normalize", "isNormalized", "codePointCount"] {
            #expect(callees.contains(expected), "main should call the bundled Kotlin function \(expected) by name")
            try expectSourceBackedCalls(named: ctx.interner.intern(expected), in: body, context: ctx)
        }
        try expectResolvedKIRCallTargets(in: body, context: ctx)
        #expect(
            callees.isDisjoint(with: [
                runtimeCallee(.stringNormalizeFlat),
                runtimeCallee(.stringIsNormalizedFlat),
                runtimeCallee(.stringCodePointCount),
                runtimeCallee(.stringCodePointCountFrom),
                runtimeCallee(.stringCodePointCountRange),
            ]),
            "main should not inline a direct runtime-bridge callee for these anymore; got \(callees)"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: [false, true])
    func testObjectLiteralCapturesImplicitStringReceiver(nested: Bool) throws {
        let source = nested ? """
        interface Reader { fun read(): Int }
        interface Factory { fun make(): Reader }
        fun String.reader(): Factory = object : Factory {
            override fun make(): Reader = object : Reader {
                override fun read(): Int = get(0).code
            }
        }
        """ : """
        interface Reader { fun read(): Int }
        fun String.reader(): Reader = object : Reader {
            override fun read(): Int = get(0).code
        }
        fun main() { println("A".reader().read()) }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let reader = try #require(ctx.symbol("reader"))
        let receiverSymbol = SyntheticSymbolScheme.receiverParameterSymbol(for: reader)
        let receiverType = try #require(sema.symbols.functionSignature(for: reader)?.receiverType)
        let getCall = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == ctx.interner.intern("get")
        })
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: getCall) == receiverSymbol)

        let capturingObjects = sema.symbols.allSymbols().filter {
            sema.bindings.objectLiteralCaptureSymbols(for: $0.id).contains(receiverSymbol)
        }
        #expect(capturingObjects.count == (nested ? 2 : 1))
        for object in capturingObjects {
            #expect(sema.symbols.nominalLayout(for: object.id)?.fieldOffsets[receiverSymbol] != nil)
        }
        #expect(sema.bindings.capturedLocalType(for: receiverSymbol) == receiverType)

        let getBinding = try #require(sema.bindings.callBinding(for: getCall))
        let read = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name) == "read" && function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == getBinding.chosenCallee
            }
        })
        let receiver = try #require(read.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == getBinding.chosenCallee else { return nil }
            return arguments.first
        }.first)
        #expect(module.arena.exprType(receiver) == receiverType)
        let objectReceiver = try #require(read.params.first?.symbol)
        #expect(read.body.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                  result == receiver, let object = arguments.first else { return false }
            return resolveForwardedSymbolRef(object, in: read.body, module: module) == objectReceiver
        })
    }
}

extension BuildKIRRegressionTests {
    private func allVtableMethodRegistrations(
        in module: KIRModule,
        interner: StringInterner
    ) -> [(slot: Int64, method: SymbolID)] {
        findAllKIRFunctions(in: module).flatMap { function in
            var intConstants: [KIRExprID: Int64] = [:]
            var symbolConstants: [KIRExprID: SymbolID] = [:]
            for instruction in function.body {
                if case let .constValue(result, .intLiteral(value)) = instruction {
                    intConstants[result] = value
                }
                if case let .constValue(result, .symbolRef(symbol)) = instruction {
                    symbolConstants[result] = symbol
                }
            }
            return function.body.compactMap { instruction -> (slot: Int64, method: SymbolID)? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "__kk_object_register_vtable_method",
                      arguments.count == 3,
                      let slot = intConstants[arguments[1]],
                      let method = symbolConstants[arguments[2]]
                else { return nil }
                return (slot, method)
            }
        }
    }

    /// The `kotlin.Any.toString` vtable slot only exists when the stdlib is
    /// imported from the `.kklib` artifact: the source-injected `kotlin.Any`
    /// deliberately keeps an empty vtable, so this KUU-3111 regression test
    /// must run against `allowDefaultStdlibLibrary`.
    private func anyToStringVtableSlot(
        of nominalName: String,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> Int64 {
        let anyToString = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"), interner.intern("Any"), interner.intern("toString"),
        ]).first { sema.symbols.symbol($0)?.kind == .function })
        let nominal = try #require(sema.symbols.lookup(fqName: [interner.intern(nominalName)]))
        let slot = try #require(sema.symbols.nominalLayout(for: nominal)?.vtableSlots[anyToString])
        return Int64(slot)
    }

    @Test
    func toStringOverrideRegistersFlatImplementationInVtableSlot() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        open class Base {
            override fun toString(): String = "base"
        }
        class Child : Base() {
            override fun toString(): String = "child"
        }
        fun probe(): Base {
            return Child()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner

        let slot = try anyToStringVtableSlot(of: "Child", sema: sema, interner: interner)
        let slotRegistrations = allVtableMethodRegistrations(in: module, interner: interner)
            .filter { $0.slot == slot }
        #expect(!slotRegistrations.isEmpty)

        #expect(
            slotRegistrations.contains {
                sema.symbols.externalLinkName(for: $0.method) == "kk_any_member_to_string"
            },
            "the uniform raw kk_any_member_to_string entry must stay registered in the vtable slot"
        )

        let registeredFunctionNames = slotRegistrations.compactMap {
            module.arena.function(for: $0.method).map { interner.resolve($0.name) }
        }
        #expect(
            !registeredFunctionNames.contains { $0.hasPrefix("kk_any_to_string_bridge_") },
            "the raw Any-dispatch bridge must not be stored in the vtable slot: \(registeredFunctionNames)"
        )

        let anyBridgeRegistrations = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return interner.resolve(callee)
            }
        }
        #expect(anyBridgeRegistrations.contains("kk_object_register_any_to_string"))
    }

    @Test
    func inheritedToStringKeepsRuntimeSymbolInVtableSlot() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        open class Base
        fun probe(): Base {
            return Base()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let slot = try anyToStringVtableSlot(of: "Base", sema: sema, interner: context.interner)
        let slotRegistrations = allVtableMethodRegistrations(in: module, interner: context.interner)
            .filter { $0.slot == slot }
        #expect(!slotRegistrations.isEmpty)
        #expect(
            slotRegistrations.contains {
                sema.symbols.externalLinkName(for: $0.method) == "kk_any_member_to_string"
            },
            "the runtime Any.toString member should stay registered for the slot"
        )
    }

    @Test
    func anyMemberCallsOnBaseReceiverUseBridgeNotVtable() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        abstract class Base
        class Impl(val v: Int) : Base() {
            override fun toString(): String = "I$v"
            override fun hashCode(): Int = v
            override fun equals(other: Any?): Boolean = other is Impl && other.v == v
        }
        fun probeToString(b: Base): String = b.toString()
        fun probeHashCode(b: Base): Int = b.hashCode()
        fun probeEquals(b: Base, o: Any?): Boolean = b.equals(o)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let interner = context.interner

        for name in ["probeToString", "probeHashCode", "probeEquals"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: interner)
            let virtualCallees = extractVirtualCallees(from: body, interner: interner)
            #expect(
                !virtualCallees.contains { $0.hasPrefix("kk_any_member_") },
                "\(name) must not vtable-dispatch an Any member; virtualCallees: \(virtualCallees)"
            )
            let callees = extractCallees(from: body, interner: interner)
            #expect(
                callees.contains { $0.hasPrefix("kk_any_member_") },
                "\(name) must call the Any-member bridge directly; callees: \(callees)"
            )
        }
    }
}
#endif
