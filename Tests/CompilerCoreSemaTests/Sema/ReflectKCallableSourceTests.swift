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
    @Test(arguments: [false, true])
    func importedCallableReturnBinderRetainsDeclarationIdentity(hasMetadata: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "reflect"], symbols: symbols, interner: interner)
        let name = interner.intern("KCallable")
        let path = pkg + [name]
        let owner = symbols.define(
            kind: .interface, name: name, fqName: path,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let binderName = interner.intern("Result")
        let binder = hasMetadata ? symbols.define(
            kind: .typeParameter, name: binderName, fqName: path + [binderName],
            declSite: nil, visibility: .private, flags: [.importedLibrary]
        ) : nil
        let declaredCall: SymbolID?
        let declaredSignature: FunctionSignature?
        let callName = interner.intern("call")
        if let binder {
            symbols.setParentSymbol(owner, for: binder)
            types.setNominalTypeParameterSymbols([binder], for: owner)
            types.setNominalTypeParameterVariances([.out], for: owner)
            let result = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            let member = symbols.define(
                kind: .function, name: callName, fqName: path + [callName],
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
            symbols.setParentSymbol(owner, for: member)
            let signature = FunctionSignature(
                receiverType: types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(result)]))),
                parameterTypes: [types.nullableAnyType], returnType: result,
                valueParameterIsVararg: [true], typeParameterSymbols: [binder], classTypeParameterCount: 1
            )
            symbols.setFunctionSignature(signature, for: member)
            declaredCall = member
            declaredSignature = signature
        } else {
            declaredCall = nil
            declaredSignature = nil
        }
        // Other reflection families already have declared source gates;
        // isolate the callable bootstrap and its imported nominal authority.
        let keys: Set<BundledMemberKey> = [
            BundledMemberKey(ownerFQName: pkg + ["KMutableProperty", "Setter"].map(interner.intern),
                             name: interner.intern("property"), arity: 0),
            BundledMemberKey(ownerFQName: pkg + [interner.intern("KProperty0")],
                             name: interner.intern("get"), arity: 0),
        ]
        let index = BundledDeclarationIndex(keys: keys, nominalFQNames: [])
        var previous: SymbolID?
        for _ in 0 ..< 2 {
            phase.registerSyntheticPropertyInterfaceStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: index
            )
            #expect(types.kCallableInterfaceSymbol == owner)
            let current = try #require(types.nominalTypeParameterSymbols(for: owner).first)
            #expect(types.nominalTypeParameterSymbols(for: owner) == [current])
            #expect(types.nominalTypeParameterVariances(for: owner) == [.out])
            let legacy = symbols.lookupAll(fqName: path + [interner.intern("R")])
            if let binder {
                #expect(current == binder)
                #expect(legacy.isEmpty)
            } else {
                #expect(legacy == [current])
            }
            #expect(symbols.parentSymbol(for: current) == owner)
            if let declaredCall, let declaredSignature {
                #expect(symbols.lookupAll(fqName: path + [callName]) == [declaredCall])
                #expect(symbols.functionSignature(for: declaredCall) == declaredSignature)
            } else {
                #expect(symbols.lookupAll(fqName: path + [callName]).isEmpty)
            }
            if let previous {
                #expect(current == previous)
            }
            previous = current
        }
    }

    @Test(arguments: [false, true], ["bare", "source", "imported", "legacyImported"])
    func functionGenericShellFollowsItsOwnDeclarationOwner(callableSource: Bool, functionMode: String) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "reflect"], symbols: symbols, interner: interner)
        let callableName = pkg + [interner.intern("KCallable")]
        let functionName = pkg + [interner.intern("KFunction")]
        let syntheticBinderName = functionName + [interner.intern("R")]
        var owners = Set<[InternedString]>()
        if callableSource { owners.insert(callableName) }
        if functionMode == "source" { owners.insert(functionName) }
        let callable = phase.ensureInterfaceSymbol(named: "KCallable", in: pkg, symbols: symbols, interner: interner)
        let function = phase.ensureInterfaceSymbol(named: "KFunction", in: pkg, symbols: symbols, interner: interner)
        var importedBinder: SymbolID?
        if functionMode == "imported" || functionMode == "legacyImported" {
            symbols.insertFlags(.importedLibrary, for: function)
            symbols.markImportedStdlibSymbol(function)
        }
        if functionMode == "imported" {
            let name = interner.intern("Result")
            let binder = symbols.define(kind: .typeParameter, name: name, fqName: functionName + [name],
                                        declSite: nil, visibility: .private, flags: [.importedLibrary])
            symbols.setParentSymbol(function, for: binder)
            types.setNominalTypeParameterSymbols([binder], for: function)
            types.setNominalTypeParameterVariances([.out], for: function)
            let argument = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            symbols.setSupertypeTypeArgs([.invariant(argument)], for: function, supertype: callable)
            types.setNominalSupertypeTypeArgs([.invariant(argument)], for: function, supertype: callable)
            importedBinder = binder
        }
        let keys: Set<BundledMemberKey> = [
            BundledMemberKey(ownerFQName: pkg + ["KMutableProperty", "Setter"].map(interner.intern),
                             name: interner.intern("property"), arity: 0),
            BundledMemberKey(ownerFQName: pkg + [interner.intern("KProperty0")],
                             name: interner.intern("get"), arity: 0),
        ]
        phase.registerSyntheticPropertyInterfaceStubs(symbols: symbols, types: types, interner: interner,
            bundledIndex: BundledDeclarationIndex(keys: keys, nominalFQNames: owners))

        #expect(types.kCallableInterfaceSymbol == callable)
        #expect(types.kFunctionInterfaceSymbol == function)
        #expect(symbols.directSupertypes(for: function).contains(callable))
        // The existing KCallable member fallback is still controlled by
        // KCallable, not the presence of the independent KFunction nominal.
        let calls = symbols.lookupAll(fqName: callableName + [interner.intern("call")])
        #expect(calls.isEmpty == callableSource)
        if let call = calls.first {
            #expect(symbols.functionSignature(for: call)?.valueParameterIsVararg == [true])
        }
        if functionMode == "source" {
            #expect(symbols.lookupAll(fqName: syntheticBinderName).isEmpty)
            #expect(types.nominalTypeParameterSymbols(for: function).isEmpty)
            #expect(types.nominalSupertypeTypeArgs(for: function, supertype: callable).isEmpty)
            return
        }
        let binder = try #require(types.nominalTypeParameterSymbols(for: function).first)
        #expect(types.nominalTypeParameterSymbols(for: function) == [binder])
        #expect(types.nominalTypeParameterVariances(for: function) == [.out])
        #expect(symbols.parentSymbol(for: binder) == function)
        if let importedBinder {
            #expect(binder == importedBinder)
            #expect(symbols.lookupAll(fqName: syntheticBinderName).isEmpty)
        } else {
            #expect(symbols.lookupAll(fqName: syntheticBinderName) == [binder])
        }
        let argument = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        #expect(symbols.supertypeTypeArgs(for: function, supertype: callable) == [.invariant(argument)])
        #expect(types.nominalSupertypeTypeArgs(for: function, supertype: callable) == [.invariant(argument)])
    }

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
