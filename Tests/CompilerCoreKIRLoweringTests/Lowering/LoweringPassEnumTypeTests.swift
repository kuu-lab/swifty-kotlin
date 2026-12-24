#if canImport(Testing)
@testable import CompilerCore
import Testing
import Foundation
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test(arguments: ["Any", "Any?"])
    func deferredArrayInitializerStoresNominalBoxInErasedSlot(_ elementType: String) throws {
        let source = """
        enum class Entry { FIRST, SECOND }
        fun select(index: Int): Entry = Entry.valueOf(if (index == 0) "FIRST" else "SECOND")
        fun populate(): Array<\(elementType)> = Array<\(elementType)>(2) { select(it) }
        """
        let ctx = try loweringContext(from: source, includeStdlib: false)
        let body = try findKIRFunctionBody(named: "populate", in: try #require(ctx.kir), interner: ctx.interner)
        let boxedEntries = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_enum_box_ordinal"
            else { return nil }
            return result
        })
        let storedEntries = body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_array_set",
                  arguments.count == 3
            else { return nil }
            return arguments[2]
        }
        try #require(storedEntries.count == 1)
        #expect(boxedEntries.contains(storedEntries[0]))
    }

    @Test
    func enumOrdinalsAreWrittenToEntryGlobals() throws {
        let ctx = try loweringContext(
            from: "enum class Entry { FIRST, SECOND }; fun entry(): Entry = Entry.SECOND",
            moduleName: "EnumOrdinalGlobals", includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        for (index, name) in ["FIRST", "SECOND"].enumerated() {
            let entry = try #require(sema.symbols.lookupAll(
                fqName: [ctx.interner.intern("Entry"), ctx.interner.intern(name)]
            ).first)
            #expect(functions.contains { function in
                function.body.contains { instruction in
                    guard case let .storeGlobal(value, symbol) = instruction, symbol == entry,
                          case let .intLiteral(ordinal) = module.arena.expr(value)
                    else { return false }
                    return ordinal == Int64(index)
                }
            })
        }
    }

    @Test
    func reifiedEnumValuesKeepsDeclarationOrderAndExcludesDelegationStorage() throws {
        let ctx = makeContextFromSource(
            """
            interface Payload { fun payload(): Int }
            object Impl : Payload { override fun payload(): Int = 7 }
            enum class Choice : Payload by Impl { ZULU, ALPHA }
            fun valuesFromIntrinsic(): Array<Choice> = enumValues<Choice>()
            """,
            moduleName: "DelegatedEnumEntryOrder", includeStdlib: false
        )
        // Supply only the intrinsic declaration, not the bundled stdlib.
        // Its origin is required because a user declaration with the same
        // name intentionally does not get the intrinsic lowering.
        _ = ctx.sourceManager.addFile(path: "/enum-entry-test/kotlin/EnumValues.kt", contents: Data("""
            package kotlin
            public inline fun <reified T : Enum<T>> enumValues(): Array<T> = null!!
            """.utf8), origin: .bundledStdlib)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "valuesFromIntrinsic", in: module, interner: ctx.interner)
        let namesByValue = Dictionary(body.compactMap { instruction -> (KIRExprID, String)? in
            guard case let .constValue(value, .stringLiteral(name)) = instruction else { return nil }
            return (value, ctx.interner.resolve(name))
        }, uniquingKeysWith: { lhs, _ in lhs })
        let boxedNames = body.compactMap { instruction -> String? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_enum_box_ordinal", arguments.count == 3
            else { return nil }
            return namesByValue[arguments[1]]
        }
        #expect(boxedNames == ["ZULU", "ALPHA"])
    }

    @Test
    func enumOrdinalsAreWrittenToEntryGlobals() throws {
        let ctx = try loweringContext(
            from: "enum class Entry { FIRST, SECOND }; fun entry(): Entry = Entry.SECOND",
            moduleName: "EnumOrdinalGlobals", includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        for (index, name) in ["FIRST", "SECOND"].enumerated() {
            let entry = try #require(sema.symbols.lookupAll(
                fqName: [ctx.interner.intern("Entry"), ctx.interner.intern(name)]
            ).first)
            #expect(functions.contains { function in
                function.body.contains { instruction in
                    guard case let .storeGlobal(value, symbol) = instruction, symbol == entry,
                          case let .intLiteral(ordinal) = module.arena.expr(value)
                    else { return false }
                    return ordinal == Int64(index)
                }
            })
        }
    }

    @Test
    func testEnumEntryBodyOverridesResolveAndLowerThroughOrdinalDispatch() throws {
        let source = """
        enum class E(val w: Int) {
            X(1) {
                override fun f() = "x"
            },
            Y(2) {
                override fun f() = "y"
            };
            abstract fun f(): String
        }

        enum class Op {
            PLUS {
                override fun apply(a: Int, b: Int) = a + b
            },
            TIMES {
                override fun apply(a: Int, b: Int) = a * b
            };
            abstract fun apply(a: Int, b: Int): Int
        }

        fun main() {
            println(E.X.f())
            println(Op.TIMES.apply(2, 3))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumEntryBody", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "enum entry body references should resolve: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let dispatchFunctions = functions.filter {
            ctx.interner.resolve($0.name).hasPrefix("$enumEntryDispatch$")
        }
        #expect(dispatchFunctions.count == 2)

        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(mainCallees.filter { $0.hasPrefix("$enumEntryDispatch$") }.count == 2)

        for dispatch in dispatchFunctions {
            let targetCalls = dispatch.body.compactMap { instruction -> (SymbolID, Int)? in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                      let symbol = symbol,
                      (callee == ctx.interner.intern("f") || callee == ctx.interner.intern("apply"))
                else {
                    return nil
                }
                return (symbol, arguments.count)
            }
            #expect(targetCalls.count == 2)
            #expect(targetCalls.allSatisfy { $0.1 == 1 || $0.1 == 3 })
            #expect(targetCalls.allSatisfy { symbol, _ in
                functions.contains { $0.symbol == symbol }
            })
        }
    }

    @Test
    func testSecondaryConstructorOnlyEnumBodyValLowersWithoutUnresolvedCall() throws {
        let source = """
        enum class Test {
            A(0),
            B;

            val n: Int

            constructor(n: Int) { this.n = n }
            constructor() : this(0)
        }
        fun main() { println(Test.A.n == Test.B.n) }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumSecondaryConstructorBodyVal", includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "secondary-constructor enum body val should lower without verifier errors: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let ensureInit = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "$enumEnsureInit$"
        })
        #expect(!ensureInit.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "n"
        })
    }

    @Test
    func testEnumEntryBodyOverrideInheritedFromInterfaceUsesOrdinalDispatch() throws {
        let source = """
        interface F {
            fun f(): String
        }

        enum class E : F {
            X {
                override fun f() = "x"
            },
            Y {
                override fun f() = "y"
            };
        }

        fun main() {
            println(E.X.f())
            println(E.Y.f())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumEntryBodyInterface", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "interface-inherited enum entry overrides should resolve: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let dispatchFunctions = functions.filter {
            ctx.interner.resolve($0.name).hasPrefix("$enumEntryDispatch$")
        }
        #expect(dispatchFunctions.count == 1)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        #expect(extractCallees(from: mainBody, interner: ctx.interner).contains {
            $0.hasPrefix("$enumEntryDispatch$")
        })
    }

    @Test
    func testImplicitThisInterfaceCallInsideEnumMemberUsesOrdinalDispatch() throws {
        let source = """
        interface Fun { fun f(): String = "F" }
        enum class E : Fun {
            X { override fun f() = "XF" },
            Y;
            fun test() = f()
        }
        fun main() {
            println(E.X.test())
            println(E.Y.test())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumImplicitThisInterfaceDispatch", emit: .kirDump, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "implicit-this interface call in enum member should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let testBody = try findKIRFunctionBody(named: "test", in: module, interner: ctx.interner)
        let testCallees = extractCallees(from: testBody, interner: ctx.interner)
        #expect(
            testCallees.contains { $0.hasPrefix("$enumEntryDispatch$") },
            "unqualified f() must call the $enumEntryDispatch$ helper, got \(testCallees)"
        )
        #expect(testBody.allSatisfy { instruction in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  symbol != nil
            else {
                return true
            }
            return ctx.interner.resolve(callee) != "f"
        })
    }

    @Test
    func testInnerClassInEnumEntryBodyResolvesAndLowers() throws {
        let source = """
        enum class A {
            X {
                val x = "OK"
                inner class Inner {
                    val y = x
                }
                val z = Inner()
                override val test: String
                    get() = z.y
            };
            abstract val test: String
        }
        fun boxA() = A.X.test

        enum class B {
            X {
                val x = "OK"
                inner class Inner {
                    fun foo() = this@X.x
                }
                val z = Inner()
                override val test = z.foo()
            };
            abstract val test: String
        }
        fun boxB() = B.X.test

        enum class Mode {
            A {
                inner class Child
                val child = Child()
            }
        }

        class RegularOwner {
            inner class Child
        }
        fun ordinaryInnerControl() = RegularOwner().Child()

        enum class EntryControl {
            A {
                val result = "OK"
                fun read() = result
                override val value = read()
            };
            abstract val value: String
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumEntryNestedInnerClass", emit: .kirDump, includeStdlib: true)
        let diagnosticSummary = ctx.diagnostics.diagnostics.map { $0.message }.joined(separator: ", ")
        #expect(
            !ctx.diagnostics.hasError,
            "enum-entry nested inner classes should resolve and lower: \(diagnosticSummary)"
        )

        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let computedGetterHelpers = functions.filter { function in
            ctx.interner.resolve(function.name).hasPrefix("$enumConstructorProperty$")
                && function.body.contains { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return callee == ctx.interner.intern("get")
                }
        }
        #expect(computedGetterHelpers.count == 1)

        let sema = try #require(ctx.sema)
        let entryClassName = ctx.interner.intern("Child")
        let expectedFQName = ["Mode", "A", "Child"].map { ctx.interner.intern($0) }
        let child = try #require(sema.symbols.lookupByShortName(entryClassName).first { symbol in
            sema.symbols.symbol(symbol)?.fqName == expectedFQName
        })
        #expect(sema.symbols.symbol(child)?.flags.contains(.innerClass) == true)
        #expect(sema.symbols.outerInstanceFieldSymbol(for: child) != nil)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testGenericEnumPropertiesBypassStoredFieldReads() throws {
        let source = """
        fun <T : Enum<T>> enumName(value: T): String = value.name
        fun <T : Enum<T>> enumOrdinal(value: T): Int = value.ordinal
        fun <T : Enum<T>> T.implicitName(): String = name
        fun baseName(value: Enum<*>): String = value.name
        enum class E { A, B }
        fun concreteName(value: E): String = value.name
        fun concreteOrdinal(value: E): Int = value.ordinal
        fun main() { println(enumName(E.A)) }
        """
        let ctx = try loweringContext(from: source, moduleName: "GenericEnumProperties", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let concreteName = try findKIRFunctionBody(named: "concreteName", in: module, interner: ctx.interner)
        #expect(extractCallees(from: concreteName, interner: ctx.interner).contains {
            $0.hasPrefix("$enumOrdinalToName$")
        })
    }

    @Test
    func testEnumNameOnFunctionParameterLowersToHelperCallWithReceiver() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun printName(d: Direction) {
            println(d.name)
        }
        fun main() {
            printName(Direction.NORTH)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumNameDynamicParam", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "printName", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains("name"),
                "the raw unresolved \"name\" call must be rewritten away; callees: \(callees)")
        #expect(callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "expected a rewrite to $enumOrdinalToName$<id>; callees: \(callees)")

        let helperCalls = body.compactMap { instruction -> Int? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee).hasPrefix("$enumOrdinalToName$")
            else { return nil }
            return arguments.count
        }
        #expect(helperCalls == [1], "the receiver must survive as the helper's sole argument; got: \(helperCalls)")
    }

    @Test
    func testEnumOrdinalOnFunctionParameterLowersToUnboxCallWithReceiver() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun printOrdinal(d: Direction) {
            println(d.ordinal)
        }
        fun main() {
            printOrdinal(Direction.SOUTH)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumOrdinalDynamicParam", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "printOrdinal", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains("ordinal"),
                "the raw unresolved \"ordinal\" call must be rewritten away; callees: \(callees)")
    }

    @Test
    func testEnumNameOnCollectionHOFLambdaParameterLowersToHelperCall() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun main() {
            listOf(Direction.NORTH, Direction.SOUTH).forEach { d -> println(d.name) }
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumNameHOFLambdaParam", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let allCallees = findAllKIRFunctions(in: module).flatMap { function in
            extractCallees(from: function.body, interner: ctx.interner)
        }

        #expect(!allCallees.contains("name"),
                "the raw unresolved \"name\" call must be rewritten away; callees: \(allCallees)")
        #expect(allCallees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "expected a rewrite to $enumOrdinalToName$<id>; callees: \(allCallees)")
    }

    @Test
    func testEnumNameOnLiteralEntryReceiverStaysOnFastPath() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun main() {
            println(Direction.NORTH.name)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumNameLiteralConstFold", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        let sema = try #require(ctx.sema)
        let northSymbol = try #require(sema.symbols.allSymbols().first {
            $0.kind == .field && $0.name == ctx.interner.intern("NORTH")
        })
        let northNameHelper = ctx.interner.resolve(
            NameMangler.enumEntryNameHelperName(for: northSymbol, interner: ctx.interner)
        )

        #expect(!callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "a literal entry receiver should stay on the per-entry helper fast path; callees: \(callees)")
        #expect(!callees.contains("name"), "callees: \(callees)")
        #expect(callees.contains(northNameHelper),
                "expected the literal fast path's per-entry helper call; callees: \(callees)")

        let nameHelperBody = try findKIRFunctionBody(named: northNameHelper, in: module, interner: ctx.interner)
        let stringLiterals = nameHelperBody.compactMap { instruction -> String? in
            guard case let .constValue(_, value) = instruction, case let .stringLiteral(s) = value else { return nil }
            return ctx.interner.resolve(s)
        }
        #expect(stringLiterals.contains("NORTH"), "expected \(northNameHelper) to return the \"NORTH\" literal; got: \(stringLiterals)")
    }

    @Test
    func testEnumNameOnLiteralEntryDoesNotTriggerLazyInit() throws {
        let source = """
        var result = "OK"
        enum class E { OK; init { result = "Fail" } }
        fun box() = if (E.OK.name != "OK") "Fail 1" else result
        fun main() { println(box()) }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumNameNoInit", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let boxBody = try findKIRFunctionBody(named: "box", in: module, interner: ctx.interner)
        let callees = extractCallees(from: boxBody, interner: ctx.interner)

        #expect(!callees.contains("$enumEnsureInit$"),
                "E.OK.name folds to a constant; the enum's init must not run; callees: \(callees)")

        let sema = try #require(ctx.sema)
        let entrySymbol = try #require(sema.symbols.allSymbols().first {
            $0.kind == .field && $0.name == ctx.interner.intern("OK")
        })
        #expect(!boxBody.contains { instruction in
            switch instruction {
            case let .constValue(_, .symbolRef(symbol)),
                 let .loadGlobal(_, symbol):
                symbol == entrySymbol.id
            default:
                false
            }
        }, "the dead entry materialization should have been folded away")

        #expect(callees.contains(where: { $0.contains("$enumName$") }),
                "expected the per-entry name helper call; callees: \(callees)")
    }

    // Unlike `.name`, kotlinc does NOT const-fold `E.OK.ordinal`: the entry
    // load still happens, so `<clinit>` must run. Guard against an
    // over-eager fold that would diverge from the JVM.
    @Test
    func testEnumOrdinalOnLiteralEntryStillTriggersLazyInit() throws {
        let source = """
        var result = "OK"
        enum class E { OK; init { result = "Fail" } }
        fun box() = if (E.OK.ordinal != 0) "Fail 1" else result
        fun main() { println(box()) }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumOrdinalKeepsInit", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let boxBody = try findKIRFunctionBody(named: "box", in: module, interner: ctx.interner)
        let callees = extractCallees(from: boxBody, interner: ctx.interner)
        #expect(callees.contains("$enumEnsureInit$"),
                "E.OK.ordinal still loads the entry on the JVM; the enum's init must run; callees: \(callees)")
    }

    @Test
    func testEnumEntryLocalReadStillTriggersLazyInit() throws {
        let source = """
        var result = "OK"
        enum class E { OK; init { result = "Fail" } }
        fun box(): String {
            val e = E.OK
            return if (e.name != "OK") "Fail 1" else result
        }
        fun main() { println(box()) }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumLocalEntryInit", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let boxBody = try findKIRFunctionBody(named: "box", in: module, interner: ctx.interner)
        let callees = extractCallees(from: boxBody, interner: ctx.interner)
        #expect(callees.contains("$enumEnsureInit$"),
                "val e = E.OK is a real entry load; the enum's init must still run; callees: \(callees)")
    }

    @Test
    func testEnumNameOnImplicitReceiverLowersToHelperCallWithReceiver() throws {
        let source = """
        enum class Dir { N, S; fun greet() = name.lowercase() }
        fun main() {
            println(Dir.N.greet())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumNameImplicitReceiver", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "greet", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains("name"),
                "the raw unresolved \"name\" call must be rewritten away; callees: \(callees)")
        #expect(callees.contains(where: { $0.hasPrefix("$enumOrdinalToName$") }),
                "expected a rewrite to $enumOrdinalToName$<id>; callees: \(callees)")
    }

    @Test
    func testEnumOrdinalOnImplicitReceiverLowersToUnboxCall() throws {
        let source = """
        enum class Dir { N, S; fun index() = ordinal }
        fun main() {
            println(Dir.S.index())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumOrdinalImplicitReceiver", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "index", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains("ordinal"),
                "the raw unresolved \"ordinal\" call must be rewritten away; callees: \(callees)")
    }

    @Test
    func testEnumConstructorPropertyOnImplicitReceiverLowersToHelperCall() throws {
        let source = """
        enum class Color(val rgb: Int) {
            RED(0xFF0000), GREEN(0x00FF00), BLUE(0x0000FF);
            fun hex() = rgb.toString(16)
        }
        fun main() {
            println(Color.RED.hex())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "EnumConstructorPropertyImplicitReceiver", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "hex", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(where: { $0.hasPrefix("$enumConstructorProperty$") }),
                "expected a rewrite to the $enumConstructorProperty$ helper; callees: \(callees)")
    }
}
#endif
