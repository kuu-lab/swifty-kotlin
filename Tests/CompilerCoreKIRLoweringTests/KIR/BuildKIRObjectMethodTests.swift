#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    /// Callee names invoked inside the synthesized `equals` body of the named
    /// data class. The synthesized body only exists after `LoweringPhase`
    /// (DataEnumSealedSynthesisPass), so callers must run `runToLowering`.
    func dataClassEqualsCalleeNames(
        of nominalName: String,
        in module: KIRModule,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> [String] {
        let equals = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern(nominalName), interner.intern("equals"),
        ]).first { sema.symbols.symbol($0)?.kind == .function })
        let function = try #require(module.arena.function(for: equals))
        return function.body.compactMap { instruction -> String? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            return interner.resolve(callee)
        }
    }

    @Test
    func dataClassEqualsUsesCanonicalDoubleEquality() throws {
        let context = try loweringContext(from: """
        data class D(val x: Double)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "D", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.contains("kk_double_equals"))
        #expect(!callees.contains("kk_op_eq"))
    }

    @Test
    func dataClassEqualsUsesCanonicalFloatEquality() throws {
        let context = try loweringContext(from: """
        data class F(val x: Float)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "F", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.contains("kk_float_equals"))
        #expect(!callees.contains("kk_op_eq"))
    }

    @Test
    func dataClassEqualsKeepsOpEqForIntegerProperties() throws {
        let context = try loweringContext(from: """
        data class M(val i: Int, val l: Long, val d: Double)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "M", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.filter { $0 == "kk_op_eq" }.count == 2)
        #expect(callees.filter { $0 == "kk_double_equals" }.count == 1)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func dataClassComponentUsesConstructorPropertyWithSameNamedMemberExtension() throws {
        let context = try loweringContext(from: """
        data class A(val x: Int) {
            val Int.x: Int get() = this
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner
        let component = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern("A"), interner.intern("component1"),
        ]).first { sema.symbols.symbol($0)?.kind == .function })
        let function = try #require(module.arena.function(for: component))

        #expect(function.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == interner.intern("kk_array_get_inbounds")
        }, "component1() should read the primary-constructor property's backing field")
    }
}

extension BuildKIRRegressionTests {
    @Test
    func dataClassEqualsUsesNullAwareCanonicalDoubleEquality() throws {
        let context = try loweringContext(from: """
        data class D(val x: Double?)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "D", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.contains("kk_nullable_double_equals"))
        #expect(!callees.contains("kk_op_eq"))
    }

    @Test
    func dataClassEqualsUsesNullAwareCanonicalFloatEquality() throws {
        let context = try loweringContext(from: """
        data class F(val x: Float?)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "F", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.contains("kk_nullable_float_equals"))
        #expect(!callees.contains("kk_op_eq"))
    }

    @Test
    func dataClassEqualsUsesStructuralEqualityForOtherNullablePrimitives() throws {
        let context = try loweringContext(from: """
        data class M(val i: Int?, val l: Long?, val b: Boolean?)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "M", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.filter { $0 == "kk_structural_eq" }.count == 3)
        #expect(!callees.contains("kk_op_eq"))
    }

    @Test
    func dataClassEqualsMixesNullAndNonNullFloatingCallees() throws {
        let context = try loweringContext(from: """
        data class X(val a: Double, val b: Double?, val c: Int)
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)

        let callees = try dataClassEqualsCalleeNames(
            of: "X", in: module, sema: sema, interner: context.interner
        )
        #expect(callees.filter { $0 == "kk_double_equals" }.count == 1)
        #expect(callees.filter { $0 == "kk_nullable_double_equals" }.count == 1)
        #expect(callees.filter { $0 == "kk_op_eq" }.count == 1)
    }
}

extension BuildKIRRegressionTests {
    /// `kotlin.Any.toString` slots found in the synthesized `toString` body of
    /// the named data class — the only dispatch slot a class-typed property's
    /// stringification may use. The synthesized body only exists after
    /// `LoweringPhase` (DataEnumSealedSynthesisPass), so callers must run
    /// `runToLowering`, not `runToKIR`.
    private func dataClassToStringVirtualSlots(
        of nominalName: String,
        in module: KIRModule,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> [Int64] {
        let toString = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern(nominalName), interner.intern("toString"),
        ]).first { sema.symbols.symbol($0)?.kind == .function })
        let function = try #require(module.arena.function(for: toString))
        return function.body.compactMap { instruction -> Int64? in
            guard case let .virtualCall(_, _, _, _, _, _, _, dispatch) = instruction,
                  case let .vtable(slot) = dispatch
            else { return nil }
            return Int64(slot)
        }
    }

    private func memberVtableSlot(
        _ member: InternedString,
        of nominalName: String,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> Int64 {
        let memberSymbol = try #require(sema.symbols.lookupAll(fqName: [
            interner.intern(nominalName), member,
        ]).first { sema.symbols.symbol($0)?.kind == .function })
        let nominal = try #require(sema.symbols.lookup(fqName: [interner.intern(nominalName)]))
        let slot = try #require(sema.symbols.nominalLayout(for: nominal)?.vtableSlots[memberSymbol])
        return Int64(slot)
    }

    private func anyToStringSlot(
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
    func dataClassToStringUsesAnyVtableSlotForBaseTypedProperty() throws {
        TestStdlibCache.shared.prepare()
        let context = try loweringContext(from: """
        open class Base {
            override fun toString(): String = "base"
        }
        class Child : Base() {
            override fun toString(): String = "child"
        }
        data class Holder(val value: Base)
        """, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner

        let anySlot = try anyToStringSlot(of: "Base", sema: sema, interner: interner)
        let virtualSlots = try dataClassToStringVirtualSlots(
            of: "Holder", in: module, sema: sema, interner: interner
        )
        #expect(virtualSlots == [anySlot])
    }

    @Test
    func dataClassToStringAvoidsOrphanSlotForDataClassProperty() throws {
        TestStdlibCache.shared.prepare()
        let context = try loweringContext(from: """
        data class Inner(val x: Int)
        data class Holder(val inner: Inner)
        """, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner

        let anySlot = try anyToStringSlot(of: "Inner", sema: sema, interner: interner)
        let orphanSlot = try memberVtableSlot(
            interner.intern("toString"), of: "Inner", sema: sema, interner: interner
        )
        let virtualSlots = try dataClassToStringVirtualSlots(
            of: "Holder", in: module, sema: sema, interner: interner
        )
        #expect(orphanSlot != anySlot)
        #expect(virtualSlots == [anySlot])
    }

    @Test
    func dataClassToStringFallsBackForInterfaceTypedProperty() throws {
        TestStdlibCache.shared.prepare()
        let context = try loweringContext(from: """
        interface Named {
            override fun toString(): String
        }
        data class Holder(val value: Named)
        """, allowDefaultStdlibLibrary: true)
        #expect(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let interner = context.interner

        let virtualSlots = try dataClassToStringVirtualSlots(
            of: "Holder", in: module, sema: sema, interner: interner
        )
        #expect(virtualSlots.isEmpty)
    }
}

extension BuildKIRRegressionTests {
    @Test func companionToStringOverrideRegistersAnyErasedBridge() throws {
        let ctx = try kirContext(from: """
        object Named {
            override fun toString(): String = "named"
        }
        class Outer {
            private companion object {
                override fun toString(): String = "OK"
            }
            class Nested { fun foo(): Any = Outer.Companion }
            fun test() = Nested().foo().toString()
        }
        fun main() { println(Outer().test()) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        func registersAnyToStringBridge(_ function: KIRFunction) -> Bool {
            function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == "kk_object_register_any_to_string"
            }
        }
        let objectInit = try #require(functions.first { function in
            ctx.interner.resolve(function.name).hasPrefix("__object_init_")
        })
        #expect(registersAnyToStringBridge(objectInit))
        let companionInit = try #require(functions.first { function in
            ctx.interner.resolve(function.name).hasPrefix("__companion_init_")
        })
        #expect(registersAnyToStringBridge(companionInit))
    }
}

extension BuildKIRRegressionTests {
    @Test func samWrapperEqualsHashCodeRegisterErasedOverrides() throws {
        let ctx = try kirContext(from: """
        fun interface E {
            override fun equals(other: Any?): Boolean
        }
        fun interface H {
            override fun hashCode(): Int
        }
        fun main() {
            val e = E { it -> it == null }
            val h = H { 42 }
            val a: Any = e
            val b: Any = h
            println(a.equals(e))
            println(b.hashCode())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)

        var symbolConstants: [KIRExprID: SymbolID] = [:]
        for instruction in mainBody {
            if case let .constValue(result, .symbolRef(symbol)) = instruction {
                symbolConstants[result] = symbol
            }
        }
        for registerCallee in ["kk_object_register_equals_override", "kk_object_register_hashcode_override"] {
            let registration = try #require(mainBody.first { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == registerCallee
            }, "the SAM wrapper object must register its erased-Any \(registerCallee) override")
            guard case let .call(_, _, arguments, _, _, _, _, _) = registration,
                  arguments.count == 2,
                  let methodSymbol = symbolConstants[arguments[1]],
                  let owner = sema.symbols.parentSymbol(for: methodSymbol),
                  let ownerInfo = sema.symbols.symbol(owner)
            else {
                Issue.record("\(registerCallee) must take the wrapper method symbol")
                continue
            }
            #expect(
                ctx.interner.resolve(ownerInfo.name).hasPrefix("kk_sam_wrapper_"),
                "the registered \(registerCallee) argument must be the synthesized SAM wrapper method, got owner \(ctx.interner.resolve(ownerInfo.name))"
            )
        }
    }

    @Test func nonAnySamWrapperDoesNotRegisterErasedEqualsHashCode() throws {
        let ctx = try kirContext(from: """
        fun interface F {
            fun invoke(): Int
        }
        fun main() {
            val f = F { 1 }
            println(f.invoke())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        #expect(!mainBody.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            let name = ctx.interner.resolve(callee)
            return name == "kk_object_register_equals_override" || name == "kk_object_register_hashcode_override"
        }, "non-Any SAMs must not occupy the erased-Any equals/hashCode slots")
    }
}

extension BuildKIRRegressionTests {
    @Test func samWrapperToStringRegistersAnyErasedBridge() throws {
        let ctx = try kirContext(from: """
        fun interface SomeFun {
            override fun toString(): String
        }
        fun main() {
            val o = SomeFun { "O" }
            println(o.toString())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)

        var symbolConstants: [KIRExprID: SymbolID] = [:]
        for instruction in mainBody {
            if case let .constValue(result, .symbolRef(symbol)) = instruction {
                symbolConstants[result] = symbol
            }
        }
        let registration = try #require(mainBody.first { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "kk_object_register_any_to_string"
        }, "the SAM wrapper object must register its Any-erased toString bridge")
        guard case let .call(_, _, arguments, _, _, _, _, _) = registration,
              arguments.count == 2,
              let bridgeSymbol = symbolConstants[arguments[1]]
        else {
            Issue.record("kk_object_register_any_to_string must take a bridge symbol argument")
            return
        }
        let bridge = try #require(
            module.arena.function(for: bridgeSymbol),
            "the registered toString argument must be a generated bridge function"
        )
        #expect(ctx.interner.resolve(bridge.name).hasPrefix("kk_any_to_string_bridge_"))
        let implCall = try #require(bridge.body.first { instruction in
            guard case .call = instruction else { return false }
            return true
        }, "the bridge must forward to the SAM wrapper toString implementation")
        guard case let .call(implSymbol, _, _, _, _, _, _, _) = implCall,
              let implSymbol,
              let owner = sema.symbols.parentSymbol(for: implSymbol),
              let ownerInfo = sema.symbols.symbol(owner)
        else {
            Issue.record("the bridge call must carry the wrapper toString symbol")
            return
        }
        #expect(
            ctx.interner.resolve(ownerInfo.name).hasPrefix("kk_sam_wrapper_"),
            "the bridge must call the synthesized SAM wrapper toString, got owner \(ctx.interner.resolve(ownerInfo.name))"
        )
    }

    @Test func memberExtensionToStringDoesNotRegisterAnyErasedBridge() throws {
        let ctx = try kirContext(from: """
        class C { fun Int.toString() = "ext" }
        fun interface F { fun Int.toString(): String }
        fun main() {
            val c: Any = C()
            val f: Any = F { "v" }
            println(c.toString())
            println(f.toString())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        #expect(!mainBody.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "kk_object_register_any_to_string"
        }, "member extensions must not occupy the erased-Any toString slot")
    }
}
#endif
