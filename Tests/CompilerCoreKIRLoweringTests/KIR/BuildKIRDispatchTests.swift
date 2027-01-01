#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func testSetRuntimeDispatchPreservesSelectedUserExtensions() throws {
        let ctx = try kirContext(from: """
        package sample
        fun Set<Int>.contains(marker: String): String = marker
        fun MutableSet<Int>.add(marker: String): String = marker
        fun MutableSet<Int>.remove(marker: String): String = marker
        fun MutableSet<Int>.clear(marker: String): String = marker
        fun customContains(s: Set<Int>): String = s.contains("local")
        fun customAdd(s: MutableSet<Int>): String = s.add("local")
        fun customRemove(s: MutableSet<Int>): String = s.remove("local")
        fun customClear(s: MutableSet<Int>): String = s.clear("local")
        fun normalContains(s: Set<Int>): Boolean = s.contains(1)
        fun normalAdd(s: MutableSet<Int>): Boolean = s.add(1)
        fun normalRemove(s: MutableSet<Int>): Boolean = s.remove(1)
        fun normalClear(s: MutableSet<Int>) = s.clear()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (custom, normal, name, bridge) in [
            ("customContains", "normalContains", "contains", "__kk_set_contains"),
            ("customAdd", "normalAdd", "add", "__kk_mutable_set_add"),
            ("customRemove", "normalRemove", "remove", "__kk_mutable_set_remove"),
            ("customClear", "normalClear", "clear", "__kk_mutable_set_clear"),
        ] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["sample", name].map(ctx.interner.intern)
            ))
            let customBody = try findKIRFunctionBody(named: custom, in: module, interner: ctx.interner)
            #expect(kirCalls(in: customBody).contains {
                $0.symbol == symbol && ctx.interner.resolve($0.callee) == name && $0.arguments.count == 2
            })
            #expect(!kirCalls(in: customBody).contains { ctx.interner.resolve($0.callee) == bridge })
            let normalBody = try findKIRFunctionBody(named: normal, in: module, interner: ctx.interner)
            #expect(normalBody.contains {
                switch $0 {
                case let .call(_, callee, _, _, _, _, _, _),
                     let .virtualCall(_, callee, _, _, _, _, _, _):
                    return ctx.interner.resolve(callee) == bridge
                default: return false
                }
            })
        }
    }

    @Test
    func openClassWithoutSubtypesRegistersVirtualMethodsAndGetters() throws {
        let context = try kirContext(from: """
        open class Leaf {
            open fun value(): Int = 7
            open val count: Int get() = 9
        }
        fun probe(): Int {
            val leaf = Leaf()
            return leaf.value() + leaf.count
        }
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let leaf = try #require(context.symbol("Leaf"))
        #expect(sema.symbols.directSubtypes(of: leaf).isEmpty)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let constants = body.reduce(into: [KIRExprID: Int]()) { values, instruction in
            if case let .constValue(result, .intLiteral(value)) = instruction {
                values[result] = Int(value)
            }
        }
        let registered = Set(body.compactMap { instruction -> Int? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  context.interner.resolve(callee) == "__kk_object_register_vtable_method",
                  arguments.count == 3 else { return nil }
            if let slot = constants[arguments[1]] {
                #expect(module.arena.expr(arguments[1]) == .intLiteral(Int64(slot)))
            }
            #expect(module.arena.exprType(arguments[2]) == sema.types.intType)
            #expect(body.contains { definition in
                guard case let .constValue(result, .symbolRef(symbol)) = definition,
                      result == arguments[2] else { return false }
                return module.arena.expr(result) == .symbolRef(symbol)
            })
            return constants[arguments[1]]
        })
        let dispatched = Set(body.compactMap { instruction -> Int? in
            guard case let .virtualCall(_, _, _, _, _, _, _, .vtable(slot)) = instruction else { return nil }
            return slot
        })
        #expect(!dispatched.isEmpty)
        let property = try #require(context.symbol("Leaf.count"))
        let layout = try #require(sema.symbols.nominalLayout(for: leaf))
        let getterSlots = Set(layout.vtableSlots.compactMap { accessor, slot -> Int? in
            guard let decoded = SyntheticSymbolScheme.decodedPropertyAccessor(accessor),
                  decoded.property == property, decoded.kind == .getter else { return nil }
            return slot
        })
        #expect(getterSlots.count == 1)
        #expect(getterSlots.isSubset(of: registered))
        #expect(dispatched.isSubset(of: registered))
        #expect(extractVirtualCallees(from: body, interner: context.interner).contains("value"))
    }
}

extension BuildKIRRegressionTests {
    @Test
    func binaryOperatorOnBaseTypedReceiverDispatchesVirtually() throws {
        let source = """
        abstract class Shape { abstract operator fun plus(n: Int): Int }
        class Sq(val s: Int) : Shape() { override operator fun plus(n: Int) = s * s + n }
        open class A(val v: Int) : Comparable<A> { override fun compareTo(other: A): Int = v - other.v }
        class B(v: Int) : A(v) { override fun compareTo(other: A): Int = other.v - v }
        open class E { override fun equals(other: Any?) = false; override fun hashCode() = 1 }
        class F : E() { override fun equals(other: Any?) = true; override fun hashCode() = 0 }
        fun plusProbe(x: Shape): Int = x + 1
        fun compareProbe(x: A): Boolean = x < A(2)
        fun equalsProbe(x: E): Boolean = x == E()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        for (probe, callee) in [("plusProbe", "plus"), ("compareProbe", "compareTo"), ("equalsProbe", "equals")] {
            let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
            let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)
            #expect(virtualCallees.contains(callee), "\(probe): expected virtual \(callee), got virtual \(virtualCallees), direct \(extractCallees(from: body, interner: ctx.interner))")
        }
    }

    @Test
    func containsOperatorOnBaseTypedReceiverDispatchesVirtually() throws {
        let source = """
        open class Bag { open operator fun contains(x: Int): Boolean = false }
        class EvenBag : Bag() { override fun contains(x: Int): Boolean = x % 2 == 0 }
        fun inProbe(c: Bag): Boolean = 4 in c
        fun notInProbe(c: Bag): Boolean = 3 !in c
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        for probe in ["inProbe", "notInProbe"] {
            let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
            let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)
            #expect(virtualCallees.contains("contains"), "\(probe): got virtual \(virtualCallees), direct \(extractCallees(from: body, interner: ctx.interner))")
        }
    }

    @Test
    func arrayListGetOnSubclassReceiverDispatchesVirtually() throws {
        let source = """
        open class BaseStringList : ArrayList<String>()
        class StringList : BaseStringList() {
            public override fun get(index: Int): String = "StringList.get()"
        }
        fun probe(l: BaseStringList): String = l.get(0)
        fun indexProbe(l: BaseStringList): String = l[0]
        fun directProbe(l: ArrayList<String>): String = l.get(0)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        for probe in ["probe", "indexProbe", "directProbe"] {
            let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
            let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)
            #expect(
                virtualCallees.contains("get"),
                "\(probe): expected virtual get, got virtual \(virtualCallees), direct \(extractCallees(from: body, interner: ctx.interner))"
            )
        }
    }

    @Test
    func destructuringOverriddenComponentsDispatchesVirtually() throws {
        let source = """
        open class P(val a: Int, val b: Int) { open operator fun component1() = a; open operator fun component2() = b }
        class Q(a: Int, b: Int) : P(a, b) { override fun component1() = a * 10; override fun component2() = b * 10 }
        fun declProbe(p: P): Int { val (x, y) = p; return x + y }
        fun loopProbe(ps: List<P>): Int { var s = 0; for ((x, y) in ps) s += x + y; return s }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        for probe in ["declProbe", "loopProbe"] {
            let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
            let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)
            #expect(virtualCallees.contains("component1"), "\(probe): got virtual \(virtualCallees)")
            #expect(virtualCallees.contains("component2"), "\(probe): got virtual \(virtualCallees)")
        }
    }
}

extension BuildKIRRegressionTests {
    // KUU-3726: a value-class receiver is its unboxed payload at the call
    // site, not a `kk_object_new` object, so an inherited `kotlin.Any`
    // member must never dispatch through the nominal layout's inherited
    // Any vtable slot — the runtime reads the raw payload as a pointer and
    // `kk_vtable_lookup` traps (KSWIFTK-RUNTIME-0001). These tests need the
    // `.kklib` stdlib: the source-injected `kotlin.Any` keeps an empty
    // vtable, so only the artifact exposes the inherited slot that used to
    // trigger the bogus virtual dispatch.

    @Test
    func valueClassHashCodeCallsTaggedAnyBridgeNotVtable() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        @JvmInline value class VC(val v: Int)
        fun probe(): Int = VC(5).hashCode()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(
            named: "probe", in: module, interner: context.interner
        )

        #expect(
            extractVirtualCallees(from: body, interner: context.interner)
                .isEmpty,
            "no member may dispatch through a vtable the unboxed payload does not carry"
        )
    }

    @Test
    func valueClassEqualsCallsTaggedAnyBridgeNotVtable() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        @JvmInline value class VC(val v: Int)
        fun probe(): Boolean = VC(5).equals(VC(5))
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(
            named: "probe", in: module, interner: context.interner
        )

        #expect(
            extractVirtualCallees(from: body, interner: context.interner)
                .isEmpty,
            "no member may dispatch through a vtable the unboxed payload does not carry"
        )
    }

    @Test
    func objectBackedValueClassHashCodeSkipsVtableDispatch() throws {
        TestStdlibCache.shared.prepare()
        let context = try kirContext(from: """
        @JvmInline value class WS(val s: String)
        fun probe(): Int = WS("a").hashCode()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(
            named: "probe", in: module, interner: context.interner
        )

        #expect(
            extractVirtualCallees(from: body, interner: context.interner)
                .isEmpty,
            "no member may dispatch through a vtable the unboxed payload does not carry"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test(arguments: ["Float", "Double"])
    func testFloatingPointRangeReferencesProbeBeforeInterfaceDispatch(element: String) throws {
        let ctx = try loweringContext(from: """
        fun probe(range: ClosedFloatingPointRange<\(element)>, value: \(element)): Boolean {
            val unbound = ClosedRange<\(element)>::contains
            val bound = range::contains
            val empty = range::isEmpty
            val less = range::lessThanOrEquals
            return unbound(range, value) && bound(value) && !empty() && less(value, value)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        for member in ["contains", "isEmpty", "lessThanOrEquals"] {
            let memberName = ctx.interner.intern(member)
            #expect(functions.contains { function in
                guard let dispatchIndex = function.body.firstIndex(where: { instruction in
                    guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                          callee == memberName else { return false }
                    if case .itableDynamic = dispatch { return true }
                    return false
                }) else { return false }
                let beforeDispatch = function.body[..<dispatchIndex]
                return beforeDispatch.indices.contains { branchIndex in
                    guard case let .jumpIfEqual(lhs, rhs, fallbackLabel) = function.body[branchIndex],
                          beforeDispatch[(branchIndex + 1)...].contains(.label(fallbackLabel))
                    else { return false }
                    let beforeBranch = beforeDispatch[..<branchIndex]
                    func isNull(_ operand: KIRExprID) -> Bool {
                        beforeBranch.contains(.constValue(result: operand, value: .null))
                    }
                    return beforeBranch.contains { instruction in
                        guard case let .call(_, _, _, result?, _, _, _, _) = instruction else { return false }
                        return (result == lhs && isNull(rhs)) || (result == rhs && isNull(lhs))
                    }
                    && function.body[(dispatchIndex + 1)...].contains { if case .label = $0 { true } else { false } }
                }
            }, "Expected the \(element) \(member) callable reference to probe before its interface fallback")
        }
    }

    @Test
    func testArrayExtensionReferenceKeepsStaticDispatch() throws {
        let ctx = try loweringContext(from: """
        fun <T> probe(array: Array<T>, value: T): Boolean {
            val contains = Array<T>::contains
            return contains(array, value)
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let array = try #require(ctx.symbol("kotlin.Array"))
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .virtualCall(target, _, _, _, _, _, _, _) = instruction,
                      let target,
                      let signature = sema.symbols.functionSignature(for: target),
                      let receiver = signature.receiverType,
                      case let .classType(type) = sema.types.kind(of: sema.types.makeNonNullable(receiver)),
                      type.classSymbol == array
                else { continue }
                Issue.record("Array extension reference must use static dispatch: \(sema.symbols.symbol(target)?.fqName.map(ctx.interner.resolve) ?? [])")
            }
        }
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testTopLevelExtensionStaysStaticBesideInterfaceMemberDispatch() throws {
        let ctx = try kirContext(from: """
        import kotlin.text.Appendable

        fun <T, R : Comparable<R>, A : Appendable> largest(
            xs: List<T>,
            selector: (T) -> R,
            buffer: A
        ): T {
            buffer.append("interface")
            return xs.maxBy(selector)
        }
        """, includeStdlib: true)

        let module = try #require(ctx.kir)
        let maxByCalls = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> KIRInstruction? in
                switch instruction {
                case let .call(_, callee, _, _, _, _, _, _) where ctx.interner.resolve(callee) == "maxBy":
                    return instruction
                case let .virtualCall(_, callee, _, _, _, _, _, _) where ctx.interner.resolve(callee) == "maxBy":
                    return instruction
                default:
                    return nil
                }
            }
        }
        #expect(maxByCalls.contains { if case .call = $0 { return true }; return false })
        #expect(!maxByCalls.contains { if case .virtualCall = $0 { return true }; return false })

        let appendCalls = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> KIRInstruction? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "append"
                else { return nil }
                return instruction
            }
        }
        #expect(!appendCalls.isEmpty, "Appendable.append must retain interface virtual dispatch")
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func virtualCalls(
        named name: String,
        in module: KIRModule,
        interner: StringInterner
    ) -> [(callee: String, dispatch: KIRDispatchKind)] {
        findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> (String, KIRDispatchKind)? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                      interner.resolve(callee) == name
                else { return nil }
                return (interner.resolve(callee), dispatch)
            }
        }
    }

    @Test
    func testInterfacePropertyReferenceFunctionValueDispatchesThroughItable() throws {
        let source = """
        interface Named { val label: String }
        class Person(override val label: String) : Named
        fun labels(people: List<Person>): List<String> = people.map(Named::label)
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let getterDispatches = virtualCalls(named: "get", in: module, interner: ctx.interner)
        #expect(
            getterDispatches.contains { call in
                if case .itableDynamic = call.dispatch { return true }
                return false
            },
            "Named::label must dispatch its getter through the itable, got: \(getterDispatches)"
        )
    }

    @Test
    func testInterfacePropertyReferenceKPropertyWrapperDispatchesThroughItable() throws {
        let source = """
        interface Named { val label: String }
        class Person(override val label: String) : Named
        fun read(p: Person): String {
            val ref = Named::label
            return ref.get(p)
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let getterDispatches = virtualCalls(named: "get", in: module, interner: ctx.interner)
        #expect(
            getterDispatches.contains { call in
                if case .itableDynamic = call.dispatch { return true }
                return false
            },
            "KProperty1 wrapper for Named::label must dispatch through the itable, got: \(getterDispatches)"
        )
    }

    @Test
    func testBoundInterfaceMethodReferenceDispatchesThroughItable() throws {
        let source = """
        interface Transformer<A, B> { fun apply(a: A): B }
        class Doubler : Transformer<Int, Int> { override fun apply(a: Int) = a * 2 }
        fun viaInterface(t: Transformer<Int, Int>): List<Int> = listOf(1, 2).map(t::apply)
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let applyDispatches = virtualCalls(named: "apply", in: module, interner: ctx.interner)
        #expect(
            applyDispatches.contains { call in
                if case .itableDynamic = call.dispatch { return true }
                return false
            },
            "t::apply must dispatch through the itable, got: \(applyDispatches)"
        )
    }

    @Test
    func testOpenClassPropertyReferenceDispatchesThroughVtable() throws {
        let source = """
        open class Base { open val tag: String get() = "base" }
        class Derived : Base() { override val tag: String get() = "derived" }
        fun tags(items: List<Base>): List<String> = items.map(Base::tag)
        fun readTag(item: Base): String = item.tag
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let getterDispatches = virtualCalls(named: "get", in: module, interner: ctx.interner)
        #expect(
            getterDispatches.contains { call in
                if case .vtable = call.dispatch { return true }
                return false
            },
            "Base::tag must dispatch its getter through the vtable, got: \(getterDispatches)"
        )
        let readBody = try findKIRFunctionBody(named: "readTag", in: module, interner: ctx.interner)
        let property = try #require(ctx.symbol("Base.tag"))
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
        let sema = try #require(ctx.sema)
        let base = try #require(ctx.symbol("Base"))
        let slot = try #require(sema.symbols.nominalLayout(for: base)?.vtableSlots[getter])
        #expect(readBody.contains { instruction in
            guard case let .virtualCall(symbol, callee, _, arguments, result, canThrow, thrownResult, .vtable(actualSlot)) = instruction
            else { return false }
            return symbol == getter && callee == ctx.interner.intern("get")
                && arguments.isEmpty && result != nil && !canThrow && thrownResult == nil
                && actualSlot == slot
        })
    }
}
#endif
