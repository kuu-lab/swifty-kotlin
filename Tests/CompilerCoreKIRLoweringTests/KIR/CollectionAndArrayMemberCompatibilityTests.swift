import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct ArrayFillCompatibilityTests {
    @Test(arguments: [("IntArray", "Int"), ("LongArray", "Long"), ("Array<String?>", "String?")])
    func ordinaryLoweringRetainsTheUnresolvedRuntimeContract(arrayType: String, elementType: String) throws {
        let ctx = try kirContext(
            from: "fun fillCompat(array: \(arrayType), value: \(elementType)) { array.fill(value) }",
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "fillCompat", in: try #require(ctx.kir), interner: ctx.interner)
        let calls = body.filter { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(name) == "kk_array_fill"
        }
        try #require(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = calls[0] else {
            Issue.record("Expected a receiver-plus-element runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 2)
        #expect(!canThrow)
        #expect(thrown == nil)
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
        #expect(symbol == nil)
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

@Suite
struct CollectionIsNullOrEmptyBindingTests {
    @Test
    func memberPlannerPreservesOwnerAndExtensionSymbolTransport() {
        let fixture = makeKIRDirectLoweringFixture()
        let base = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Base"])
        let child = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Child"])
        fixture.symbols.setDirectSupertypes([base], for: child)
        let member = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "Base", "member"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: fixture.types.intType), for: member
        )
        let receiverType = fixture.types.make(.classType(ClassType(classSymbol: child)))
        let extensionMember = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "extensionProbe"])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: receiverType, parameterTypes: [], returnType: fixture.types.intType),
            for: extensionMember
        )
        func select(_ owner: SymbolID, _ name: String, nullable: Bool = false) -> SymbolID? {
            LeanMemberCallBindingPlanner.select(
                rootOwner: owner, nullableReceiver: nullable, nonNullReceiverType: receiverType,
                argumentTypes: [], calleeName: fixture.interner.intern(name),
                sema: fixture.sema, interner: fixture.interner, ownerTypeArguments: []
            )
        }
        #expect(select(child, "member") == member)
        #expect(select(child, "extensionProbe", nullable: true) == extensionMember)
        #expect(select(child, "extensionProbe") == nil)
        #expect(select(SymbolID(rawValue: Int32.min), "member") == nil)
        #expect(select(SymbolID(rawValue: Int32.max), "member") == nil)
    }

    @Test(arguments: ["Collection", "List", "Set", "Map", "Array"])
    func selectedCollectionExtensionUsesOrdinaryCallAndUnboundProbeDoesNotFabricateBridge(_ family: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nullableCollection(_ name: String) -> TypeID {
            let typeSymbol = defineSemanticSymbol(
                in: fixture, kind: name == "Array" ? .class : .interface,
                fqName: name == "Array" ? ["kotlin", name] : ["kotlin", "collections", name]
            )
            let genericArgs: [TypeArg] = name == "Map"
                ? [.invariant(fixture.types.stringType), .invariant(fixture.types.intType)]
                : [.invariant(fixture.types.intType)]
            return fixture.types.make(
                .classType(ClassType(classSymbol: typeSymbol, args: genericArgs, nullability: .nullable))
            )
        }
        let receiverType = nullableCollection(family)
        let declarationReceiver = ["Map", "Collection", "Array"].contains(family)
            ? receiverType : nullableCollection("Collection")
        let calleeName = interner.intern("isNullOrEmpty")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)

        func lower(withBinding source: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: [], range: range),
                type: fixture.types.booleanType, fixture: fixture
            )
            if let source {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(source))
                } else {
                    fixture.bindings.bindCall(
                        expr, binding: CallBinding(chosenCallee: source, substitutedTypeArguments: [], parameterMapping: [:])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: [], ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            if source == nil {
                for instruction in instructions {
                    guard case let .call(_, name, _, _, _, _, _, _) = instruction else { continue }
                    #expect(name == calleeName)
                }
                return (nil, calleeName)
            }
            try #require(instructions.count == 1)
            guard case let .call(symbol, name, args, returned, canThrow, thrown, _, _) = instructions[0] else {
                Issue.record("Expected a sole direct call")
                return (nil, calleeName)
            }
            #expect(args == [loweredReceiver])
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
            return (symbol, name)
        }

        _ = try lower()

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: family == "Array"
                ? [interner.intern("kotlin"), calleeName]
                : [interner.intern("kotlin"), interner.intern("collections"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: declarationReceiver, parameterTypes: [], returnType: fixture.types.booleanType),
            for: source
        )
        for recovered in [false, true] {
            let (boundSymbol, boundName) = try lower(withBinding: source, recovered: recovered)
            #expect(boundSymbol == source)
            #expect(boundName == calleeName)
        }
    }

    @Test(arguments: ["List<Int>?", "Collection<Int>?", "Array<Int>?", "Set<Int>?", "Map<String, Int>?"])
    func absentDeclarationIsNotAnImplicitCollectionQuery(type: String) throws {
        let context = makeContextFromSource("""
        package kotlin.collections
        interface Set<out T> : Collection<T>
        interface Map<K, out V>
        fun query(value: \(type)): Boolean = value.isNullOrEmpty()
        """, includeStdlib: false)
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func ordinarySourceDeclarationsResolveAllFiveReceiverFamilies() throws {
        let context = makeContextFromSource("""
        package kotlin.collections
        interface Set<out T> : Collection<T>
        interface Map<K, out V>
        fun <T> Collection<T>?.isNullOrEmpty(): Boolean = this == null
        fun <T> Array<out T>?.isNullOrEmpty(): Boolean = this == null
        fun <K, V> Map<out K, V>?.isNullOrEmpty(): Boolean = this == null
        fun list(x: List<Int>?): Boolean = x.isNullOrEmpty()
        fun set(x: Set<Int>?): Boolean = x.isNullOrEmpty()
        fun map(x: Map<String, Int>?): Boolean = x.isNullOrEmpty()
        fun array(x: Array<Int>?): Boolean = x.isNullOrEmpty()
        fun collection(x: Collection<Int>?): Boolean = x.isNullOrEmpty()
        """, includeStdlib: false)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let name = context.interner.intern("isNullOrEmpty")
        var count = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id), callee == name else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "collections", "isNullOrEmpty"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            count += 1
        }
        #expect(count == 5)
    }

}
