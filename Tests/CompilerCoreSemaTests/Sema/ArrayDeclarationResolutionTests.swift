@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ArrayReductionAccumulatorResolutionTests {
    @Test
    func declaredArrayReductionsAllowAccumulatorSupertype() throws {
        let ctx = try semaContext(from: """
        interface Value
        class Item : Value
        class Result : Value
        fun inferred(vararg values: Item): Value =
            values.reduce { _: Value, _ -> Result() }
        fun indexed(values: Array<out Item>): Value =
            values.reduceIndexed<Value, Item> { _, _, _ -> Result() }
        fun nullable(values: Array<out Item>): Value? =
            values.reduceOrNull { _: Value, _ -> Result() }
        fun indexedNullable(values: Array<out Item>): Value? =
            values.reduceIndexedOrNull<Value, Item> { _, _, _ -> Result() }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        for name in ["reduce", "reduceIndexed", "reduceOrNull", "reduceIndexedOrNull"] {
            let ids = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            #expect(ids.count == 1)
            let id = try #require(ids.first)
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(info) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal array receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(info.classSymbol))
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
            #expect(binding.substitutedTypeArguments.count == 2)
        }
    }

    @Test
    func unrelatedAccumulatorAndUnknownLabelAreRejected() throws {
        let ctx = try semaContext(from: """
        interface Value
        class Item : Value
        fun bad(values: Array<out Item>): Value =
            values.reduce<Value, Item> { _, _ -> "wrong" }
        fun wrongLabel(values: Array<Item>) =
            values.reduce(other = { a, _: Item -> a })
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0469", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }

    @Test
    func localArrayReductionExtensionWins() throws {
        let ctx = try semaContext(from: """
        fun Array<out Int>.reduce(op: (Int, Int) -> Int): String = "local"
        fun test(values: Array<Int>): String = values.reduce { a, b -> a + b }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = memberCallExprIDs(
            named: "reduce", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
        )
        #expect(ids.count == 1)
        let id = try #require(ids.first)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
    }
}

struct ArrayFirstNotNullOfSourceBindingTests {
    @Test
    func arrayReceiverBindsSourceBackedArrayFirstNotNullOf() throws {
        let ctx = try semaContext(from: """
        fun pick(values: Array<String>): Int = values.firstNotNullOf { it.toIntOrNull() }

        fun pickProjected(values: Array<out String?>): String = values.firstNotNullOf { it }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ids = memberCallExprIDs(
            named: "firstNotNullOf",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 2)
        let expectedFQName = ["kotlin", "collections", "firstNotNullOf"].map { ctx.interner.intern($0) }
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName == expectedFQName)
            let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(receiver)) else {
                Issue.record("Expected a class receiver, got \(sema.types.kind(of: receiver))")
                continue
            }
            let receiverSymbol = try #require(sema.symbols.symbol(receiverClass.classSymbol))
            #expect(ctx.interner.resolve(receiverSymbol.name) == "Array")
        }
    }
}

@Suite
struct ArrayIsEmptyResolutionTests {
    @Test
    func bindsArrayIsEmptyToBundledExtensionsOrUnsignedMembers() throws {
        let extensions = [
            "Array<out Number>", "BooleanArray", "ByteArray", "CharArray", "DoubleArray",
            "FloatArray", "IntArray", "LongArray", "ShortArray",
        ]
        let members = ["UByteArray", "UShortArray", "UIntArray", "ULongArray"]
        let source = """
        @file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

        \((extensions + members).enumerated().map { index, receiver in
            "fun test\(index)(value: \(receiver)): Boolean = value.isEmpty()"
        }.joined(separator: "\n"))
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "isEmpty", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == extensions.count + members.count)

        var extensionCalls = 0
        var memberOwners: Set<String> = []
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
            let path = symbol.fqName.map(ctx.interner.resolve)
            if path == ["kotlin", "collections", "isEmpty"] {
                extensionCalls += 1
            } else {
                let owner = try #require(sema.symbols.parentSymbol(for: callee).flatMap(sema.symbols.symbol))
                #expect(path == ["kotlin", ctx.interner.resolve(owner.name), "isEmpty"])
                memberOwners.insert(ctx.interner.resolve(owner.name))
            }
        }
        #expect(extensionCalls == extensions.count)
        #expect(memberOwners == Set(members))
    }

    @Test
    func noStdlibDoesNotInventIsEmpty() throws {
        let ctx = try semaContext(
            from: """
            fun generic(xs: Array<String>) = xs.isEmpty()
            fun signed(xs: IntArray) = xs.isEmpty()
            fun unsigned(xs: UIntArray) = xs.isEmpty()
            """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 3)
    }

    @Test
    func localOverloadsRemainOrdinary() throws {
        let ctx = try semaContext(
            from: """
            fun IntArray.isEmpty(): String = "local"
            fun <T> Array<out T>.isEmpty(): String = "generic-local"
            fun signed(xs: IntArray): String = xs.isEmpty()
            fun generic(xs: Array<String>): String = xs.isEmpty()
            """,
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: "isEmpty", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
        )
        #expect(calls.count == 2)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName == [ctx.interner.intern("isEmpty")])
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
    }
}

@Suite
struct ArrayListConversionResolutionTests {
    @Test
    func bindsEveryArrayListConversionToItsBundledDeclaration() throws {
        let arrayElements = [
            ("Array<out String>", "String"),
            ("BooleanArray", "Boolean"), ("ByteArray", "Byte"), ("CharArray", "Char"),
            ("DoubleArray", "Double"), ("FloatArray", "Float"), ("IntArray", "Int"),
            ("LongArray", "Long"), ("ShortArray", "Short"), ("UByteArray", "UByte"),
            ("UShortArray", "UShort"), ("UIntArray", "UInt"), ("ULongArray", "ULong"),
        ]
        let source = arrayElements.enumerated().map { index, pair in
            let (array, element) = pair
            return """
            fun immutable\(index)(values: \(array)): List<\(element)> = values.toList()
            fun mutable\(index)(values: \(array)): MutableList<\(element)> = values.toMutableList()
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["toList", "toMutableList"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
            #expect(calls.count == arrayElements.count)
            for call in calls {
                let id = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let callee = try #require(sema.symbols.symbol(id))
                #expect(callee.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
                #expect(sema.symbols.isSourceBackedSymbol(id))
                #expect(!sema.symbols.isSyntheticStubSymbol(id))
            }
        }
    }

    @Test
    func noStdlibRequiresDeclarationForArrayToList() throws {
        _ = try semaContext(from: """
        fun immutable(values: IntArray) = values.toList()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toList'")], includeStdlib: false)
    }

    @Test(arguments: [
        ("IntArray", "values.toMutableList()"),
        ("LongArray", "values.toMutableList()"),
        ("Array<String?>", "values.toMutableList()"),
        ("LongArray?", "values?.toMutableList()"),
    ])
    func noStdlibRequiresDeclarationForArrayToMutableList(array: String, call: String) throws {
        _ = try semaContext(
            from: "fun mutable(values: \(array)) = \(call)",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "'toMutableList'")],
            includeStdlib: false
        )
    }

    @Test
    func noStdlibAcceptsLexicalArrayConversion() throws {
        _ = try semaContext(from: """
        fun lexical(values: IntArray): Int {
            fun IntArray.toMutableList(): Int = 7
            return values.toMutableList()
        }
        """, includeStdlib: false)
    }
}

@Suite
struct ArrayContentScopeTests {
    @Test(arguments: [false, true])
    func primitiveContentEqualsSelectsOrdinaryNullableExtensions(useLocal: Bool) throws {
        let local = useLocal
            ? "private infix fun IntArray?.contentEquals(other: IntArray?): Boolean = false"
            : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            infix fun IntArray?.contentEquals(other: IntArray?): Boolean = true
            """,
            """
            package witness
            \(local)
            fun direct(left: IntArray?, right: IntArray?): Boolean = left.contentEquals(right)
            fun infixCall(left: IntArray?, right: IntArray?): Boolean = left contentEquals right
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("contentEquals")
        let selected = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)
        }.filter { $0.name == name }
        #expect(selected.count == 2)
        let expectedOwner = (useLocal ? ["witness", "contentEquals"] : ["kotlin", "collections", "contentEquals"])
            .map(ctx.interner.intern)
        #expect(selected.allSatisfy { $0.fqName == expectedOwner })
    }

    @Test(arguments: [false, true])
    func nullablePrimitiveArrayContentUsesOrdinaryExtensionScope(useLocal: Bool) throws {
        let local = useLocal ? """
        private fun IntArray?.contentToString(): String = "local"
        private fun IntArray?.contentHashCode(): Int = 42
        """ : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray?.contentToString(): String = "library"
            fun IntArray?.contentHashCode(): Int = 0
            """,
            """
            package witness
            \(local)
            fun text(value: IntArray?): String = value.contentToString()
            fun hash(value: IntArray?): Int = value.contentHashCode()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["contentToString", "contentHashCode"] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let owner = useLocal ? ["witness"] : ["kotlin", "collections"]
            #expect(symbol.fqName == (owner + [name]).map(ctx.interner.intern))
        }
    }
}
