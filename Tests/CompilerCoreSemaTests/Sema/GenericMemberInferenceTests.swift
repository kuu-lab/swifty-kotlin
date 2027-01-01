@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Regression: an unannotated member property's initializer is type-checked in
/// the class member scope, which used to omit the class's own type parameters.
/// Explicit type arguments such as `mutableListOf<T>()` then resolved to an
/// error type that poisoned every member using the property.
@Suite
struct GenericClassPropertyInitTypeParamScopeTests {
    @Test func nullableReceiverFunctionPropertyWithExplicitClassTypeArgument() throws {
        let ctx = try semaContext(from: KotlinSourceFixtures.genericClassPropertyInitializerTypeArgument, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(memberProperty(named: "instance", ofClass: "P", in: ast, interner: ctx.interner))
        let initializer = try #require(property.initializer)
        let type = try #require(sema.bindings.exprType(for: initializer))
        guard case let .functionType(function) = sema.types.kind(of: type) else {
            Issue.record("Expected a function type, not Boolean")
            return
        }
        let receiver = try #require(function.receiver)
        #expect(sema.types.nullability(of: receiver) == .nullable)
        #expect(function.returnType == sema.types.intType)
    }

    @Test func unresolvedNullableReceiverIsDiagnosedAsAType() throws {
        try withTemporaryFile(contents: """
        fun <X> makeIt(x: X): X = x
        val instance = makeIt<Missing?.() -> Int>(null)
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("Missing")
            })
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
        }
    }

    @Test func nullableClassTypeArgumentPreservesPropertyType() throws {
        let ctx = makeContextFromSource("""
        fun <X> makeIt(x: X): X = x
        class P<T : Any> {
            private val instance = makeIt<T?>(null)
            fun f(t: T) = makeIt<T>(t)
            fun nullable(t: T?) = makeIt<T?>(t)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("P"))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        let property = try #require(ctx.symbol("P.instance"))
        let propertyType = try #require(sema.symbols.propertyType(for: property))
        #expect(sema.types.kind(of: propertyType) == .typeParam(TypeParamType(
            symbol: parameter, nullability: .nullable
        )))
    }

    @Test func unresolvedCalleeDoesNotLoseNullableClassTypeParameterScope() {
        let ctx = makeContextFromSource("""
        class P<T : Any> {
            private val instance = atomic<T?>(null)
        }
        """)
        try? runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty)
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0025" }, "\(errors)")
        #expect(errors.allSatisfy { $0.primaryRange?.start.file != nil })
    }

    @Test(arguments: [
        "makeIt<Missing?>(null)",
        "factory.makeIt<Missing?>(null)",
        "optional?.makeIt<Missing?>(null)",
        "makeIt<Box<Missing?>>(null)",
        "makeIt<Box<out Missing?>>(null)",
        "makeIt<Box<in Missing?>>(null)",
        "makeIt<() -> Missing?>(null)",
        "makeIt<Missing.() -> Int>(null)",
        "makeIt<Missing?.() -> Int>(null)",
        "makeIt<(Missing?) -> Int>(null)",
        "atomic<Missing?>(null)",
    ])
    func unresolvedTypeArgumentHasInitializerSourceRange(_ initializer: String) throws {
        let source = """
        fun <X> makeIt(x: X): X = x
        class Box<T>
        class Factory {
            fun <X> makeIt(x: X): X = x
        }
        class P<T : Any>(val factory: Factory, val optional: Factory?) {
            private val instance = \(initializer)
        }
        """
        let ctx = makeContextFromSource(source)
        try? runSema(ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0025")
        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        let diagnostic = try #require(diagnostics.first)
        #expect(diagnostic.message == "Unresolved type 'Missing'.")
        let range = try #require(diagnostic.primaryRange)
        #expect(range.start.file != .invalid)
        #expect(!ctx.sourceManager.path(of: range.start.file).isEmpty)
        #expect(ctx.sourceManager.lineColumn(of: range.start).line == 7)
        #expect(String(decoding: Array(source.utf8)[range.start.offset ..< range.end.offset], as: UTF8.self) == initializer)
    }

    @Test func repeatedUnresolvedTypeArgumentsKeepDistinctSourceRanges() throws {
        let ctx = makeContextFromSource("""
        fun <X> makeIt(x: X): X = x
        class P<T : Any> {
            private val first = makeIt<Missing?>(null)
            private val second = makeIt<Missing?>(null)
        }
        """)
        try? runSema(ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0025")
        #expect(diagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        let ranges = try diagnostics.map { try #require($0.primaryRange) }
        #expect(Set(ranges).count == 2)
        #expect(Set(ranges.map { ctx.sourceManager.lineColumn(of: $0.start).line }) == [3, 4])
    }

    private func errorDiagnostics(_ source: String) -> [String] {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        do {
            try runSema(ctx)
        } catch {
            // Tests assert on collected diagnostics.
        }
        return ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map { "\($0.code): \($0.message)" }
    }

    @Test func listPropertyWithExplicitClassTypeArgument() {
        let errors = errorDiagnostics("""
        class Stack<T> {
            private val items = mutableListOf<T>()
            fun push(x: T) { items.add(x) }
            fun pop(): T = items.removeAt(items.size - 1)
            fun peek(): T? = items.lastOrNull()
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func hashMapPropertyWithTwoClassTypeArguments() {
        let errors = errorDiagnostics("""
        class Cache<K, V> {
            private val cache = HashMap<K, V>()
            fun put(k: K, v: V) { cache[k] = v }
            fun get(k: K): V? = cache[k]
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func nestedGenericPropertyInitializer() {
        let errors = errorDiagnostics("""
        class Nested<T> {
            private val xs = mutableListOf<List<T>>()
            fun add(l: List<T>) { xs.add(l) }
            fun first(): List<T> = xs.removeAt(0)
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func abstractRepoMapPropertyWithLookupByKey() {
        let errors = errorDiagnostics("""
        abstract class Repo<T, ID> {
            protected val store = mutableMapOf<ID, T>()
            abstract fun idOf(t: T): ID
            fun save(t: T) { store[idOf(t)] = t }
            fun find(id: ID): T? = store[id]
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct GenericMemberExtensionInferenceTests {
    @Test(arguments: ["n.getOffset()", "n.getOffset<String>(\"x\")", "getOffset()"])
    func classTypeParameterRemainsLexical(call: String) throws {
        let implicit = call == "getOffset()"
        let extensionDecl = call.contains("String")
            ? "fun <U> Int.getOffset(unused: U): T = offset"
            : "fun Int.getOffset(): T = offset"
        let runDecl = implicit
            ? "fun Int.run(): T = \(call)"
            : "fun run(n: Int): T = \(call)"
        let ctx = try kirContext(from: """
        class GenericOffset<T>(private val offset: T) {
            \(extensionDecl)
            \(runDecl)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let run = try findKIRFunction(named: "run", in: module, interner: ctx.interner)
        let getOffset = try findKIRFunction(named: "getOffset", in: module, interner: ctx.interner)
        #expect(run.returnType == getOffset.returnType)
        let signature = try #require(sema.symbols.functionSignature(for: getOffset.symbol))
        #expect(signature.classTypeParameterCount == 1)
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == getOffset.symbol })
        #expect(binding.substitutedTypeArguments.first == getOffset.returnType)
    }

    @Test
    func inheritedExtensionUsesConcreteDispatchType() throws {
        let ctx = try kirContext(from: """
        open class GenericOffset<T>(private val offset: T) {
            fun Int.getOffset(): T = offset
            fun memberValue(): T = offset
        }
        class DerivedOffset : GenericOffset<String>("value") {
            fun run(n: Int) = n.getOffset()
            fun memberRun() = memberValue()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let call = try #require(sema.bindings.callBindings.first { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("getOffset")
        })
        #expect(sema.bindings.exprType(for: call.key) == sema.types.stringType)
        let memberCall = try #require(sema.bindings.callBindings.first { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("memberValue")
        })
        #expect(sema.bindings.exprType(for: memberCall.key) == sema.types.stringType)
        let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("GenericOffset")]))
        let memberSignature = try #require(sema.symbols.functionSignature(for: memberCall.value.chosenCallee))
        let memberReceiver = try #require(memberSignature.receiverType)
        // Ordinary members store the declared dispatch receiver in their
        // signature. Member extensions instead have an independent owner.
        guard case let .classType(dispatchReceiver) = sema.types.kind(of: memberReceiver) else {
            Issue.record("Expected the inherited ordinary member's nominal dispatch receiver")
            return
        }
        #expect(dispatchReceiver.classSymbol == owner)
        #expect(sema.symbols.parentSymbol(for: memberCall.value.chosenCallee) == owner)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: memberCall.value.chosenCallee) == nil)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: call.value.chosenCallee) == owner)
        #expect(sema.symbols.functionSignature(for: call.value.chosenCallee)?.receiverType == sema.types.intType)
        let module = try #require(ctx.kir)
        let run = try findKIRFunction(named: "run", in: module, interner: ctx.interner)
        #expect(run.returnType == sema.types.stringType)
        let memberRun = try findKIRFunction(named: "memberRun", in: module, interner: ctx.interner)
        #expect(memberRun.returnType == sema.types.stringType)
    }

    @Test
    func argumentCannotWidenDispatchTypeParameter() throws {
        let ctx = makeContextFromSource("""
        open class GenericOffset<T> {
            fun Int.accept(value: T) {}
        }
        class DerivedOffset : GenericOffset<String>() {
            fun run(n: Int) { n.accept(9) }
        }
        """, includeStdlib: true)
        try runToKIR(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func cachedResolutionDistinguishesDispatchTypeArguments() throws {
        let ctx = try kirContext(from: """
        class GenericOffset<T>(private val offset: T) {
            fun Int.getOffset(): T = offset
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "getOffset", in: module, interner: ctx.interner)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: function.symbol))
        let signature = try #require(sema.symbols.functionSignature(for: function.symbol))
        let parameter = try #require(signature.typeParameterSymbols.first)
        let variable = try #require(sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)[parameter])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        for type in [sema.types.intType, sema.types.stringType, sema.types.intType] {
            let receiver = sema.types.make(.classType(ClassType(
                classSymbol: owner, args: [.invariant(type)], nullability: .nonNull
            )))
            let resolved = resolver.resolveCall(
                candidates: [function.symbol],
                call: CallExpr(
                    range: makeRange(start: 0, end: 1),
                    calleeName: ctx.interner.intern("getOffset"),
                    args: [],
                    dispatchReceiverTypes: [receiver]
                ),
                expectedType: nil,
                implicitReceiverType: sema.types.intType,
                ctx: sema
            )
            #expect(resolved.diagnostic == nil)
            #expect(resolved.chosenCallee == function.symbol)
            #expect(resolved.substitutedTypeArguments[variable] == type)
        }
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 1)
    }

}

@Suite struct GenericMethodDelegationTests {
    private func makeContext(_ source: String) -> CompilationContext {
        let path = "/tmp/generic-method-delegation.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test func concreteAndInterfaceCallsInferMethodParameters() throws {
        let ctx = makeContext("""
        interface Echo { fun <T> echo(value: T): T }
        class EchoImpl : Echo { override fun <T> echo(value: T): T = value }
        class Delegate(base: Echo) : Echo by base
        fun main() { val result: Int = Delegate(EchoImpl()).echo(7) }
        fun check(concrete: Delegate, throughInterface: Echo) {
            val number: Int = concrete.echo(7)
            val text: String = concrete.echo<String>("text")
            val control: Int = throughInterface.echo(7)
            val anonymous = object : Echo by throughInterface {}
            val anonymousText: String = anonymous.echo("anonymous")
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func forwardersOwnFreshBindersAndSubstituteAllBounds() throws {
        let ctx = makeContext("""
        interface First
        interface Second
        interface Parent<C> {
            fun <T : C, U : T> choose(value: U): T
            fun <T> transform(values: List<T>, operation: (T) -> T): List<T>
            fun <T> both(value: T): T where T : First, T : Second
            fun <T : Comparable<T>> comparable(value: T): T
        }
        interface Child<C> : Parent<C>
        class Delegate<C : CharSequence>(base: Child<C>) : Child<C> by base
        class Concrete(base: Child<CharSequence>) : Child<CharSequence> by base
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in ["Delegate", "Concrete"] {
            let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            let forwarders = sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner)
            #expect(forwarders.count == 4)
            let classParameters = sema.types.nominalTypeParameterSymbols(for: owner)
            for forwarder in forwarders {
                let info = try #require(sema.symbols.classDelegationForwardingMethodInfo(for: forwarder))
                let original = try #require(sema.symbols.functionSignature(for: info.interfaceMethodSymbol))
                let signature = try #require(sema.symbols.functionSignature(for: forwarder))
                let originalParameters = Array(original.typeParameterSymbols.dropFirst(original.classTypeParameterCount))
                let methodParameters = Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
                #expect(signature.classTypeParameterCount == classParameters.count)
                #expect(Array(signature.typeParameterSymbols.prefix(classParameters.count)) == classParameters)
                #expect(Array(signature.typeParameterUpperBoundsList.prefix(classParameters.count))
                    == classParameters.map { sema.symbols.typeParameterUpperBounds(for: $0) })
                #expect(methodParameters.count == originalParameters.count)
                #expect(Set(methodParameters).isDisjoint(with: originalParameters))
                #expect(methodParameters.allSatisfy { sema.symbols.parentSymbol(for: $0) == forwarder })

                let originalClassParameters = Array(original.typeParameterSymbols.prefix(original.classTypeParameterCount))
                let allOriginalParameters = originalClassParameters + originalParameters
                let typeVars = sema.types.makeTypeVarBySymbol(allOriginalParameters)
                let classArgument = try #require(name == "Delegate"
                    ? classParameters.first.map { sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))) }
                    : sema.symbols.lookup(fqName: ["kotlin", "CharSequence"].map { ctx.interner.intern($0) }).map {
                        sema.types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull)))
                    })
                var substitution: [TypeVarID: TypeID] = [:]
                for parameter in originalClassParameters {
                    substitution[try #require(typeVars[parameter])] = classArgument
                }
                for (old, new) in zip(originalParameters, methodParameters) {
                    substitution[try #require(typeVars[old])] = sema.types.make(.typeParam(TypeParamType(
                        symbol: new, nullability: .nonNull
                    )))
                }
                func substitute(_ type: TypeID) -> TypeID {
                    sema.types.substituteTypeParameters(in: type, substitution: substitution, typeVarBySymbol: typeVars)
                }
                #expect(signature.parameterTypes == original.parameterTypes.map(substitute))
                #expect(signature.returnType == substitute(original.returnType))
                let bounds = Array(original.typeParameterUpperBoundsList.dropFirst(original.classTypeParameterCount))
                    .map { $0.map(substitute) }
                #expect(Array(signature.typeParameterUpperBoundsList.dropFirst(signature.classTypeParameterCount)) == bounds)
                #expect(methodParameters.map { sema.symbols.typeParameterUpperBounds(for: $0) } == bounds)
            }
        }
    }

    @Test(arguments: [false, true])
    func dispatchDistinguishesMethodBindersFromReceiverBinders(genericFirst: Bool) throws {
        let generic = "override fun <T> echo(value: T): T = value"
        let concrete = "override fun echo(value: String): String = value"
        let ctx = makeContext("""
        interface Contract<C> {
            fun <T> echo(value: T): T
            fun echo(value: String): String
        }
        class Impl<C> : Contract<C> {
            \(genericFirst ? generic : concrete)
            \(genericFirst ? concrete : generic)
        }
        class Delegate<C>(base: Contract<C>) : Contract<C> by base
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let contract = try #require(ctx.symbol("Contract"))
        let methods = sema.symbols.lookupAll(fqName: ["Contract", "echo"].map { ctx.interner.intern($0) })
        #expect(methods.count == 2)
        for ownerName in ["Impl", "Delegate"] {
            let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(ownerName)]))
            let implementations = sema.symbols.lookupAll(fqName: [ownerName, "echo"].map { ctx.interner.intern($0) })
            for method in methods {
                #expect(sema.symbols.parentSymbol(for: method) == contract)
                let signature = try #require(sema.symbols.functionSignature(for: method))
                let methodArity = signature.typeParameterSymbols.count - signature.classTypeParameterCount
                let expected = try #require(implementations.first {
                    guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                    return signature.typeParameterSymbols.count - signature.classTypeParameterCount == methodArity
                })
                #expect(kirFindOverrideMethod(for: method, in: owner, sema: sema, interner: ctx.interner) == expected)
            }
        }
    }

    @Test(arguments: ["concrete", "throughInterface"], [
        "bounded(7)", "bounded<Int>(7)", "choose(7)", "choose<Int>(7)",
        "both(OnlyFirst())", "second<CharSequence, Int>(\"first\", 7)"
    ])
    func invalidUpperBoundsRemainRejected(receiver: String, call: String) throws {
        let ctx = makeContext("""
        interface First
        interface Second
        class OnlyFirst : First
        interface Contract<C> {
            fun <T : CharSequence> bounded(value: T): T
            fun <T : C> choose(value: T): T
            fun <T> both(value: T): T where T : First, T : Second
            fun <A, B : A> second(first: A, value: B): B
        }
        class Delegate<C>(base: Contract<C>) : Contract<C> by base
        fun check(concrete: Delegate<CharSequence>, throughInterface: Contract<CharSequence>) {
            \(receiver).\(call)
        }
        """)
        try runSema(ctx)
        let diagnostic = call.hasPrefix("bounded") || call.hasPrefix("both")
            ? "KSWIFTK-SEMA-BOUND" : "KSWIFTK-TYPE-0001"
        assertHasDiagnostic(diagnostic, in: ctx)
    }

}
