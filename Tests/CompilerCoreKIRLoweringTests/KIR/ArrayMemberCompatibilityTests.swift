import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayFillCompatibilityTests {
    @Test(arguments: [("IntArray", "Int"), ("LongArray", "Long"), ("Array<String?>", "String?")])
    func ordinaryLoweringRetainsTheUnresolvedRuntimeContract(arrayType: String, elementType: String) throws {
        // Bare array shells no longer synthesize non-language fill members.
        let probe = "fun fillCompat(array: \(arrayType), value: \(elementType)) { array.fill(value) }"
        let missing = try semaContext(
            from: probe,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "fill")],
            includeStdlib: false
        )
        let errors = missing.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.count == 1)
        #expect(errors[0].code == "KSWIFTK-SEMA-0024")
        #expect(errors[0].message == "Unresolved member function 'fill'.")
        let missingAST = try #require(missing.ast)
        let missingSema = try #require(missing.sema)
        let missingCalls = missingAST.arena.exprs.indices.compactMap { offset -> ExprID? in
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, name, _, _, range)? = missingAST.arena.expr(id),
                  missing.interner.resolve(name) == "fill" else { return nil }
            #expect(errors[0].primaryRange == range)
            return id
        }
        try #require(missingCalls.count == 1)
        #expect(missingSema.bindings.callBinding(for: missingCalls[0]) == nil)

        // An ordinary authored extension is selected and lowered as a real
        // declaration. This is a dispatch control, not a bundled fill implementation.
        let ctx = try kirContext(
            from: """
            fun \(arrayType).fill(element: \(elementType)) {}
            \(probe)
            """,
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let declaration = try #require(ctx.symbol("fill"))
        #expect(sema.symbols.isSourceBackedSymbol(declaration))
        let calls = ast.arena.exprs.indices.compactMap { offset -> ExprID? in
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, name, _, _, _)? = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "fill" else { return nil }
            return id
        }
        try #require(calls.count == 1)
        #expect(sema.bindings.callBinding(for: calls[0])?.chosenCallee == declaration)
        let body = try findKIRFunctionBody(named: "fillCompat", in: try #require(ctx.kir), interner: ctx.interner)
        let selectedCalls = body.filter { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == declaration
        }
        try #require(selectedCalls.count == 1)
        guard case let .call(_, name, arguments, _, _, _, _, _) = selectedCalls[0] else {
            Issue.record("Expected the selected receiver-plus-element source call")
            return
        }
        #expect(ctx.interner.resolve(name) != "kk_array_fill")
        #expect(arguments.count == 2)
        #expect(!body.contains { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_fill"
        })
    }
}

@Suite
struct ArrayGetCompatibilityTests {
    @Test(arguments: [
        ("IntArray", "array.get(index)"),
        ("LongArray", "array.get(index)"),
        ("DoubleArray", "array.get(index)"),
        ("Array<String?>", "array.get(index)"),
        ("LongArray?", "array?.get(index)"),
    ])
    func ordinaryLoweringRetainsUnboundRuntimeRead(arrayType: String, expression: String) throws {
        let ctx = try loweringContext(
            from: "fun readArray(array: \(arrayType), index: Int) = \(expression)",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "readArray", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_get"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, _, _, _) = calls[0] else {
            Issue.record("Expected the runtime receiver-and-index read")
            return
        }
        // The runtime link is now owned by the selected bootstrap operator,
        // rather than an unbound spelling-based lowering fallback.
        let chosen = try #require(symbol)
        let sema = try #require(ctx.sema)
        let declaration = try #require(sema.symbols.symbol(chosen))
        let ownerName = String(arrayType.prefix { $0 != "<" && $0 != "?" })
        #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", ownerName, "get"])
        #expect(declaration.kind == .function)
        #expect(declaration.flags.contains([.synthetic, .operatorFunction, .arrayReadIntrinsic]))
        #expect(declaration.declSite == nil)
        #expect(!sema.symbols.isSourceBackedSymbol(chosen))
        let owner = try #require(sema.symbols.parentSymbol(for: chosen))
        #expect(sema.symbols.symbol(owner)?.fqName.map(ctx.interner.resolve) == ["kotlin", ownerName])
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.receiverType != nil)
        #expect(signature.parameterTypes == [sema.types.intType])
        try #require(signature.valueParameterSymbols.count == 1)
        let index = signature.valueParameterSymbols[0]
        #expect(sema.symbols.symbol(index)?.name == ctx.interner.intern("index"))
        #expect(sema.symbols.parentSymbol(for: index) == chosen)
        #expect(sema.symbols.propertyType(for: index) == sema.types.intType)
        #expect(sema.symbols.externalLinkName(for: chosen) == "kk_array_get")
        let ast = try #require(ctx.ast)
        let sourceCalls = ast.arena.exprs.indices.compactMap { offset -> ExprID? in
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                return ctx.interner.resolve(name) == "get" ? id : nil
            default:
                return nil
            }
        }
        try #require(sourceCalls.count == 1)
        #expect(sema.bindings.callBinding(for: sourceCalls[0])?.chosenCallee == chosen)
        #expect(arguments.count == 2)
        #expect(canThrow)
    }
}

@Suite
struct ArrayMemberLinkageTests {
    @Test(arguments: ["ByteArray", "UIntArray"])
    func selectedArrayMethodKeepsItsCompiledLink(receiver: String) throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)
        fun \(receiver).isEmpty(): Boolean = true
        fun probe(values: \(receiver)): Boolean = values.isEmpty()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("isEmpty"))
        // Model the actual link carried by an imported Kotlin declaration,
        // without building the whole bundled stdlib in the test.
        let compiledLink = "kk_fn_compiled_array_predicate"
        sema.symbols.setExternalLinkName(compiledLink, for: member)
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: kir, interner: ctx.interner)
        let callees = body.compactMap { instruction -> InternedString? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction, symbol == member else { return nil }
            return callee
        }
        #expect(callees == [ctx.interner.intern(compiledLink)])
    }

    @Test(arguments: ["firstNotNullOf", "firstNotNullOfOrNull"])
    func arraySearchRequiresAndPreservesDeclaredOverload(member: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Array<Int>, cutoff: Int) =
                values.\(member) { value -> if (value >= cutoff) value else null }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )

        let ctx = makeContextFromSource("""
        fun Array<Int>.\(member)(transform: (Int) -> Int?): Int? = transform(7)
        fun probe(values: Array<Int>, cutoff: Int): Int? =
            values.\(member) { value -> if (value >= cutoff) value else null }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let source = try #require(ctx.symbol(member))
        #expect(sema.symbols.isSourceBackedSymbol(source))
        let compiledLink = "kk_fn_compiled_array_search"
        sema.symbols.setExternalLinkName(compiledLink, for: source)
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: kir, interner: ctx.interner)
        let selectedCalls = body.compactMap { instruction -> InternedString? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction, symbol == source else { return nil }
            return callee
        }
        #expect(selectedCalls == [ctx.interner.intern(compiledLink)])
    }
}
