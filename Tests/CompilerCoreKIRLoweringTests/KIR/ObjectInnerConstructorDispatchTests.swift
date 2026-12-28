#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectSuperConstructorLeanTests {

    @Test(arguments: [false, true])
    func namedObjectInitializerCallsExpectedSuperConstructor(useFallback: Bool) throws {
        let source = """
        open class Overloaded {
            constructor(value: Int) {}
            constructor(value: String) {}
            constructor(value: String, extra: Int) {}
        }
        open class Single
        object FromString : Overloaded("value")
        object FromInt : Overloaded(7)
        object FromSingle : Single()
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let names = ["FromString", "FromInt", "FromSingle"]
        let objects = try names.map { name in
            try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }
        let expected = try objects.map { object in
            try #require(sema.bindings.constructorDelegationCallBinding(for: object)?.chosenCallee)
        }
        #expect(sema.symbols.functionSignature(for: expected[0])?.parameterTypes == [sema.types.stringType])
        #expect(sema.symbols.functionSignature(for: expected[1])?.parameterTypes == [sema.types.intType])
        #expect(sema.symbols.functionSignature(for: expected[2])?.parameterTypes == [])

        if useFallback {
            let bindings = BindingTable()
            for (decl, symbol) in sema.bindings.declSymbols {
                bindings.bindDecl(decl, symbol: symbol)
            }
            for (expr, type) in sema.bindings.exprTypes {
                bindings.bindExprType(expr, type: type)
            }
            ctx.sema = SemaModule(
                symbols: sema.symbols,
                types: sema.types,
                bindings: bindings,
                diagnostics: sema.diagnostics,
                interner: ctx.interner
            )
        }
        try BuildKIRPhase().run(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (object, constructor) in zip(objects, expected) {
            let initializerName = ctx.interner.intern("__object_lazy_init_\(object.rawValue)")
            let initializer = try #require(functions.first { $0.name == initializerName })
            let calls = initializer.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol,
                      sema.symbols.symbol(symbol)?.kind == .constructor
                else { return nil }
                return symbol
            }
            #expect(calls == [constructor])
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InnerClassOuterInstanceTests {
    private static let source = """
    class Outer(val x: Int) {
        inner class Inner(val y: Int) {
            fun sum() = x + y
        }
    }
    fun main() {
        val inner = Outer(1).Inner(2)
    }
    """

    @Test func testInnerClassReservesOuterFieldAsFirstOwnSlot() throws {
        let ctx = try semaContext(from: Self.source, includeStdlib: true)
        #expect(!(ctx.diagnostics.hasError),
                       "Expected inner-class program to compile without sema errors, got: \(ctx.diagnostics.diagnostics.map(\.message))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let outerFQ = [interner.intern("Outer")]
        let innerFQ = outerFQ + [interner.intern("Inner")]
        let innerSymbol = try #require(sema.symbols.lookup(fqName: innerFQ))
        #expect(sema.symbols.symbol(innerSymbol)?.flags.contains(.innerClass) == true)

        let layout = try #require(sema.symbols.nominalLayout(for: innerSymbol))
        #expect(layout.instanceFieldCount == 2, "expected $outer + y, got instanceFieldCount=\(layout.instanceFieldCount)")

        let ownFields = sema.symbols.children(ofFQName: innerFQ)
            .compactMap { sema.symbols.symbol($0) }
            .filter { $0.kind == .field || $0.kind == .property }
            .sorted { $0.id.rawValue < $1.id.rawValue }
        let outerFieldSymbol = try #require(sema.symbols.outerInstanceFieldSymbol(for: innerSymbol))
        let yFieldSymbol = try #require(sema.symbols.lookup(fqName: innerFQ + [interner.intern("y")]))
        #expect(ownFields.map(\.id) == [outerFieldSymbol, yFieldSymbol],
                       "expected $outer to be reserved before Inner's own y, got: \(ownFields.map { interner.resolve($0.name) })")

        #expect(layout.fieldOffsets[outerFieldSymbol] == 2)
        #expect(layout.fieldOffsets[yFieldSymbol] == 3)
    }

    @Test func testConstructorStoresOuterInstanceLink() throws {
        let ctx = try kirContext(from: Self.source, includeStdlib: true)
        #expect(!(ctx.diagnostics.hasError),
                       "Expected inner-class program to lower to KIR without errors, got: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(
            kirCalls(to: .objectNew, in: mainBody, interner: ctx.interner).count == 2,
            "expected Outer(1) and Inner(2) to each allocate their own object, got callees: \(mainCallees)"
        )

        let ctorBody = try findKIRFunctionBody(named: "Inner", in: module, interner: ctx.interner)
        let ctorCallees = extractCallees(from: ctorBody, interner: ctx.interner)
        #expect(
            !kirCalls(to: .arraySet, in: ctorBody, interner: ctx.interner).isEmpty,
            "expected Inner's constructor to store $outer (and y) into the new instance, got: \(ctorCallees)"
        )
    }

    @Test(arguments: [false, true])
    func testExplicitConstructorDispatchesDefaultArguments(safe: Bool) throws {
        let receiver = safe ? "outer?.Inner()" : "outer.Inner()"
        let ctx = try kirContext(from: """
        class Outer(val seed: Int) {
            inner class Inner(val n: Int = seed + 7)
        }
        fun make(outer: Outer\(safe ? "?" : "")) {
            val inner = \(receiver)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("Inner$default"), "Expected default stub dispatch, got: \(callees)")
        #expect(!callees.contains("Inner"), "Defaulted construction must not call the real constructor directly")
    }

    @Test(arguments: [false, true])
    func testExplicitConstructorMaterializesCapturedReceiverLambda(safe: Bool) throws {
        let receiver = safe ? "outer?.Inner" : "outer.Inner"
        let ctx = try kirContext(from: """
        class Outer {
            inner class Inner(val block: String.() -> String)
        }
        fun make(outer: Outer\(safe ? "?" : ""), suffix: String) {
            val inner = \(receiver) { this + suffix }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        let wrappedValues = kirCalls(to: .functionCreate(arity: 1), in: body, interner: ctx.interner).compactMap(\.result)
        try #require(!wrappedValues.isEmpty, "Expected a function value retaining the captured suffix")
        let constructor = try findKIRFunction(named: "Inner", in: module, interner: ctx.interner)
        #expect(kirCalls(to: constructor.symbol, in: body).contains {
            $0.arguments.dropFirst().contains { wrappedValues.contains($0) }
        }, "The constructor must receive the wrapped function value")
    }

    @Test func testQualifiedThisResolvesAncestorTwoOuterHopsFromObjectLiteral() throws {
        let ctx = try kirContext(from: """
        class Outer(val tag: String) {
            inner class Middle(val mtag: String) {
                fun make(): String {
                    val obj = object {
                        fun show(): String {
                            return this@Outer.tag + "/" + this@Middle.mtag
                        }
                    }
                    return obj.show()
                }
            }
        }
        fun main() {
            val o = Outer("hello")
            val m = o.Middle("world")
            val result = m.make()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "show", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains("tag"), "this@Outer.tag must not lower to an unresolved bare call, got: \(callees)")
        #expect(!callees.contains("mtag"), "this@Middle.mtag must not lower to an unresolved bare call, got: \(callees)")
    }

    @Test func testObjectLiteralCapturesPropertyTwoOuterHopsOut() throws {
        let ctx = try kirContext(from: """
        class Outer(val value: Int) {
            inner class Inner {
                inner class Deep {
                    fun make(): Int {
                        val obj = object {
                            fun compute(): Int {
                                return value + 1
                            }
                        }
                        return obj.compute()
                    }
                }
            }
        }
        fun main() {
            val o = Outer(41)
            val i = o.Inner()
            val d = i.Deep()
            val result = d.make()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "compute", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains("value"), "value must not lower to an unresolved bare call, got: \(callees)")
    }

    @Test func testBoundOuterCallableReferenceCapturesReceiverAcrossNestedInnerClasses() throws {
        let ctx = try kirContext(from: """
        class Outer {
            fun greet(extra: Int): String = "outer:$extra"
            inner class Inner {
                inner class Deep {
                    fun make(): String {
                        val obj = object {
                            fun show(): String {
                                val ref = this@Outer::greet
                                return ref(3)
                            }
                        }
                        return obj.show()
                    }
                }
            }
        }
        fun main() {
            val outer = Outer()
            println(outer.Inner().Deep().make())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .callableRef(_, member, _) = expr,
                  ctx.interner.resolve(member) == "greet"
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        let reference = try #require(references.first)
        #expect(!sema.bindings.isUnboundCallableRef(reference))

        let module = try #require(ctx.kir)
        let show = try findKIRFunctionBody(named: "show", in: module, interner: ctx.interner)
        let adapterCalls = kirCalls(in: show).filter {
            ctx.interner.resolve($0.callee).hasPrefix("kk_function_value_adapter_")
        }
        #expect(adapterCalls.count == 1)
        #expect(adapterCalls.allSatisfy { $0.arguments.count == 2 }, "The bound reference must pass its captured receiver and explicit argument.")
    }

    @Test func testQualifiedOuterPropertyAssignmentAfterCallIsEmitted() throws {
        let ctx = try kirContext(from: """
        class Outer {
            var counter: Int = 0
            fun greet(extra: Int): String = "outer:$extra"
            inner class Inner {
                inner class Deep {
                    fun make(): Int {
                        val obj = object {
                            fun show(): Int {
                                val greeting = this@Outer.greet(5)
                                this@Outer.counter = 10
                                this@Outer.counter += 1
                                return this@Outer.counter
                            }
                        }
                        return obj.show()
                    }
                }
            }
        }
        fun main() {
            val outer = Outer()
            println(outer.Inner().Deep().make())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

        let ast = try #require(ctx.ast)
        let assignments = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .memberAssign(_, name, _, _) = expr,
                  ctx.interner.resolve(name) == "counter"
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(assignments.count == 1)

        let module = try #require(ctx.kir)
        let show = try findKIRFunctionBody(named: "show", in: module, interner: ctx.interner)
        let stores = kirCalls(to: .arraySet, in: show, interner: ctx.interner)
        #expect(stores.count == 2, "Expected plain assignment and compound assignment to store the outer property.")
    }

    @Test func testInnerClassOuterCustomGetterReceivesOuterInstance() throws {
        let ctx = try kirContext(from: """
        class Outer {
            private var x = 10
            var doubled: Int
                get() = x * 2
                set(v) { x = v / 2 }
            inner class Inner {
                fun read(): Int {
                    doubled += 2
                    return doubled
                }
            }
        }
        class Accumulator {
            operator fun plusAssign(n: Int) {}
        }
        fun mutate(accumulator: Accumulator) {
            accumulator += 1
        }
        fun main() {
            val i = Outer().Inner()
            val v = i.read()
            mutate(Accumulator())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError,
                       "Expected inner-class program to lower to KIR without errors, got: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "read", in: module, interner: ctx.interner)
        let hopResults = Set(kirCalls(to: .arrayGetInbounds, in: body, interner: ctx.interner).compactMap(\.result))
        let getCall = try #require(
            kirCalls(in: body).first { ctx.interner.resolve($0.callee) == "get" },
            "expected a `get` accessor call in Inner.read(), got: \(extractCallees(from: body, interner: ctx.interner))"
        )
        #expect(
            hopResults.contains(getCall.arguments[0]),
            "the getter must receive the $outer-hopped receiver, not the inner `this`"
        )
        let property = try #require(ctx.symbol("Outer.doubled"))
        let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
        let setCall = try #require(kirCalls(to: setter, in: body).first)
        #expect(setCall.index > getCall.index)
        #expect(setCall.arguments.count == 2)
        #expect(hopResults.contains(setCall.arguments[0]))

        let mutationBody = try findKIRFunctionBody(named: "mutate", in: module, interner: ctx.interner)
        let plusAssign = try #require(ctx.symbol("Accumulator.plusAssign"))
        let operation = try #require(kirCalls(to: plusAssign, in: mutationBody).first)
        let sema = try #require(ctx.sema)
        let operationResult = try #require(operation.result)
        #expect(module.arena.exprType(operationResult) == sema.types.unitType)
        #expect(!mutationBody.dropFirst(operation.index + 1).contains {
            if case .copy = $0 { return true }
            return false
        }, "Unit-returning operator must not write back the local")
    }

    @Test func testInnerClassOuterCustomSetterReceivesOuterInstance() throws {
        let ctx = try kirContext(from: """
        class Outer {
            private var x = 10
            var doubled: Int
                get() = x * 2
                set(v) { x = v / 2 }
            inner class Inner {
                fun bump() { doubled = 30 }
            }
        }
        abstract class GenericSetter<T> { abstract var value: T }
        class IntSetter : GenericSetter<Int>() { override var value: Int = 0 }
        fun writeDirect(target: Outer) { target.doubled = 12; target.doubled += 4 }
        fun writeVirtual(target: GenericSetter<Int>) { target.value = 1; target.value += 2 }
        fun main() {
            val i = Outer().Inner()
            i.bump()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError,
                       "Expected inner-class program to lower to KIR without errors, got: \(ctx.diagnostics.diagnostics.map(\.message))")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "bump", in: module, interner: ctx.interner)
        let hopResults = Set(kirCalls(to: .arrayGetInbounds, in: body, interner: ctx.interner).compactMap(\.result))
        let setCall = try #require(
            kirCalls(in: body).first { ctx.interner.resolve($0.callee) == "set" },
            "expected a `set` accessor call in Inner.bump(), got: \(extractCallees(from: body, interner: ctx.interner))"
        )
        #expect(
            hopResults.contains(setCall.arguments[0]),
            "the setter must receive the $outer-hopped receiver, not the inner `this`"
        )

        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("Outer.doubled"))
        let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
            ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
        let directBody = try findKIRFunctionBody(named: "writeDirect", in: module, interner: ctx.interner)
        let directCalls = kirCalls(in: directBody).filter { $0.symbol == setter }
        #expect(directCalls.count == 2)
        for call in directCalls {
            try #require(call.arguments.count == 2)
            #expect(module.arena.exprType(call.arguments[1]) == sema.types.intType)
            #expect(call.result.flatMap(module.arena.exprType) == sema.types.unitType)
            #expect(!call.canThrow && call.thrownResult == nil)
        }

        let virtualBody = try findKIRFunctionBody(named: "writeVirtual", in: module, interner: ctx.interner)
        let virtualSetters = virtualBody.filter {
            guard case let .virtualCall(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return callee == ctx.interner.intern("set")
        }
        #expect(virtualSetters.count == 2)
        for instruction in virtualSetters {
            guard case let .virtualCall(_, _, _, arguments, result, canThrow, thrown, .vtable) = instruction else {
                Issue.record("expected a vtable setter")
                continue
            }
            let value = try #require(arguments.first)
            #expect(arguments.count == 1)
            #expect(module.arena.exprType(value) == sema.types.anyType)
            #expect(result.flatMap(module.arena.exprType) == sema.types.unitType)
            #expect(!canThrow && thrown == nil)
        }
    }
}
#endif
