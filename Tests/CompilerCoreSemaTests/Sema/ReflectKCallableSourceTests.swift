@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ReflectKCallableSourceTests {
    private static let fixture = SemaFixture(surface: "KCallable", includeStdlib: true)

    @Test func bundledContractHasSourceBackedMembers() throws {
        let (sema, interner) = try Self.fixture.make(source: "fun noop() {}")
        let owner = ["kotlin", "reflect", "KCallable"].map(interner.intern)
        for name in ["call", "callBy", "parameters", "typeParameters", "visibility", "isFinal", "isOpen", "isAbstract", "isSuspend", "annotations"] {
            let member = try #require(sema.symbols.lookup(fqName: owner + [interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
        }
        let callable = try #require(sema.symbols.lookup(fqName: owner))
        let layout = try #require(sema.symbols.nominalLayout(for: callable))
        #expect(layout.vtableSize == 2)
        let functionOwner = ["kotlin", "reflect", "KFunction"].map(interner.intern)
        let function = try #require(sema.symbols.lookupNominal(fqName: functionOwner))
        for name in ["isInline", "isOperator", "isInfix", "isExternal"] {
            let property = try #require(sema.symbols.lookup(fqName: functionOwner + [interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.parentSymbol(for: property) == function)
            #expect(sema.symbols.extensionPropertyReceiverType(for: property) == nil)
        }
    }

    @Test func referencesResolveInheritedCallableContract() throws {
        _ = try Self.fixture.make(source: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        class C(var v: Int) { fun f(x: Int) = x * 2 }
        fun inlineFlag(value: KFunction<*>): Boolean = value.isInline
        fun operatorFlag(value: KFunction<*>): Boolean = value.isOperator
        fun infixFlag(value: KFunction<*>): Boolean = value.isInfix
        fun externalFlag(value: KFunction<*>): Boolean = value.isExternal
        fun safeFlag(value: KFunction<*>?): Boolean? = value?.isInline
        fun modifierReference(): (KFunction<*>) -> Boolean = KFunction<*>::isInline
        fun top(a: Int = 4) = a + 1
        fun check() {
            val function = ::top
            val callable: KCallable<Int> = ::top
            val erasedResult: Int = callable.call(1)
            val result: Int = function.call(1)
            val parameters = function.parameters
            val defaultResult: Int = function.callBy(emptyMap())
            val isFinal: Boolean = function.isFinal
            val memberResult: Int = C::f.call(C(3), 21)
            val constant: Boolean = C::v.isConst
            val late: Boolean = C::v.isLateinit
            val getterResult: Int = C::v.getter.call(C(3))
            C::v.setter.call(C(3), 9)
            val directGetter: Int = C::v.getter(C(3))
            C::v.setter(C(3), 10)
        }
        """)
    }

    /// KUU-4088: a callable reference satisfies `F : KCallable<R>` /
    /// `F : KFunction<R>` bounds — the reference's return type binds R.
    /// Property references qualify too; this is the assertk `having` shape.
    @Test func callableReferenceSatisfiesKCallableTypeParameterBound() throws {
        _ = try Self.fixture.make(source: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        class Person(val name: String, val age: Int)
        fun <R, F> useK(c: F): String where F : KCallable<R> = c.name
        fun <R, F> useKFn(c: F): String where F : KFunction<R> = c.name
        fun <F> useKStar(c: F): String where F : KCallable<*> = c.name
        fun <R> take(c: KCallable<R>): String = c.name
        fun <T, R, F> having(subject: T, callable: F): String where F : (T) -> R, F : KCallable<R> = callable.name
        fun inc(x: Int) = x + 1
        fun greet(p: Person) = "hi"
        fun check() {
            useK(::inc)
            useKFn(::inc)
            useKStar(::inc)
            take(::inc)
            useK(Person::name)
            val p = Person("a", 1)
            having(p, Person::name)
            having(p, Person::age)
            having(p, ::greet)
        }
        """)
    }

    /// KUU-4088 parity: a plain lambda still cannot satisfy `F : KCallable<R>`
    /// — lambdas carry no reflective contract, so kotlinc rejects them too.
    @Test func lambdaDoesNotSatisfyKCallableTypeParameterBound() throws {
        let ctx = try semaContext(
            from: ["""
        import kotlin.reflect.KCallable
        fun <R, F> useK(c: F): String where F : KCallable<R> = c.name
        fun check() { useK { x: Int -> x + 1 } }
        """],
            expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)],
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.contains { $0.code == "KSWIFTK-TYPE-0001" },
            "Expected KSWIFTK-TYPE-0001 for a lambda against a KCallable bound, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}

@Suite
struct ReflectKCallableBootstrapIdentityTests {
    @Test func bareReflectionIdentityUsesOneInheritedContract() throws {
        let ctx = try kirContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        import kotlin.reflect.KProperty
        import kotlin.reflect.KProperty0
        import kotlin.reflect.KMutableProperty0
        import kotlin.reflect.KType

        fun callableName(value: KCallable<*>): String = value.name
        fun functionName(value: KFunction<*>): String = value.name
        fun propertyName(value: KProperty<*>): String = value.name
        fun propertyZeroName(value: KProperty0<*>): String = value.name
        fun safePropertyName(value: KMutableProperty0<*>?): String? = value?.name
        fun callableType(value: KCallable<*>): KType = value.returnType
        fun functionType(value: KFunction<*>): KType = value.returnType
        fun propertyType(value: KProperty<*>): KType = value.returnType
        fun safeFunctionType(value: KFunction<*>?): KType? = value?.returnType

        class LocalIdentity(val name: String, val returnType: Int)
        fun localName(value: LocalIdentity): String = value.name
        fun localType(value: LocalIdentity): Int = value.returnType
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let pkg = ["kotlin", "reflect"].map(ctx.interner.intern)
        let callableOwner = pkg + [ctx.interner.intern("KCallable")]
        let callable = try #require(sema.symbols.lookupNominal(fqName: callableOwner))
        let callableLayout = try #require(sema.symbols.nominalLayout(for: callable))
        let call = try #require(sema.symbols.lookup(fqName: callableOwner + [ctx.interner.intern("call")]))
        #expect(callableLayout.vtableSize == 1)
        #expect(callableLayout.vtableSlots[call] == 0)
        for name in ["KFunction", "KProperty"] {
            let owner = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern(name)]))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(layout.vtableSize == 0 && layout.itableSize == 1)
            #expect(layout.itableSlots[callable] == 0)
        }
        let names = ["name", "returnType"]
        for name in names {
            let member = ctx.interner.intern(name)
            let authoritative = try #require(sema.symbols.lookup(fqName: callableOwner + [member]))
            for receiver in ["KCallable", "KFunction", "KProperty", "KProperty0", "KMutableProperty0"] {
                let owner = pkg + [ctx.interner.intern(receiver)]
                let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
                let count = sema.types.nominalTypeParameterSymbols(for: nominal).count
                let type = sema.types.make(.classType(ClassType(
                    classSymbol: nominal, args: Array(repeating: .star, count: count)
                )))
                let found = try #require(TypeCheckHelpers().lookupMemberProperty(named: member, receiverType: type, sema: sema))
                #expect(found.symbol == authoritative, "\(receiver).\(name) must inherit KCallable's property")
                #expect(found.type == sema.symbols.propertyType(for: authoritative))
                if receiver != "KCallable" {
                    #expect(sema.symbols.lookupAll(fqName: owner + [member]).isEmpty)
                }
            }
        }

        for (functionName, link) in [
            ("callableName", "__kk_kcallable_get_name"),
            ("functionName", "__kk_kcallable_get_name"),
            ("propertyName", "__kk_kcallable_get_name"),
            ("propertyZeroName", "__kk_kcallable_get_name"),
            ("safePropertyName", "__kk_kcallable_get_name"),
            ("callableType", "__kk_kcallable_get_return_type"),
            ("functionType", "__kk_kcallable_get_return_type"),
            ("propertyType", "__kk_kcallable_get_return_type"),
            ("safeFunctionType", "__kk_kcallable_get_return_type"),
        ] {
            let function = try findKIRFunction(named: functionName, in: kir, interner: ctx.interner)
            let calls = function.body.filter { instruction in
                guard case let .call(_, name, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(name) == link else { return false }
                #expect(arguments.count == 1)
                #expect(!canThrow)
                return true
            }
            #expect(calls.count == 1, "\(functionName) must keep its existing runtime identity bridge")
        }
        for name in ["localName", "localType"] {
            let function = try findKIRFunction(named: name, in: kir, interner: ctx.interner)
            #expect(!function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ["__kk_kcallable_get_name", "__kk_kcallable_get_return_type"].contains(ctx.interner.resolve(callee))
            })
        }
    }
}
