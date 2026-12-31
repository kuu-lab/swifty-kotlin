@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KClassMemberCallTests {
    @Test func resolvesKnownMembersUsingTheCurrentInterner() {
        let interner = StringInterner()
        _ = interner.intern("unrelated")
        _ = interner.intern("isInstance")
        let knownNames = KnownCompilerNames(interner: interner)
        let probes: [(String, KClassMemberCallPolicy.Member)] = [
            ("java", .java),
            ("properties", .properties), ("objectInstance", .objectInstance),
            ("sealedSubclasses", .sealedSubclasses),
        ]
        for (literal, member) in probes {
            #expect(KClassMemberCallPolicy.Member.resolve(interner.intern(literal), knownNames: knownNames) == member)
        }
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("constructors"), knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(knownNames.isInstance, knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("isinstance"), knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("js"), knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("javaClass"), knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("other"), knownNames: knownNames) == nil)
    }

    @Test
    func bridgeDecodesActionsAndArgumentTypes() throws {
        // Lean proves the decision policy; exercise every action tag and both
        // argument-type tags at the Swift bridge.
        typealias Probe = (
            receiver: KClassMemberCallPolicy.Receiver,
            member: KClassMemberCallPolicy.Member,
            argumentCount: Int,
            projection: KClassMemberCallPolicy.Projection,
            receiverNonNull: Bool,
            action: KClassMemberCallPolicy.Action,
            argumentType: KClassMemberCallPolicy.ArgumentType
        )
        let probes: [Probe] = [
            (.classLiteral, .isInstance, 1, .invariant, true, .ordinary, .receiverArgument),
            (.classLiteral, .java, 0, .invariant, true, .java, .receiverArgument),
            (.classLiteral, .js, 0, .invariant, true, .js, .receiverArgument),
            (.value, .javaClass, 0, .invariant, true, .javaClass, .receiverArgument),
            (.value, .properties, 0, .invariant, true, .properties, .receiverArgument),
            (.value, .objectInstance, 0, .contravariant, true, .objectInstance, .any),
            (.value, .sealedSubclasses, 0, .covariant, true, .sealedSubclasses, .receiverArgument),
            (.value, .constructors, 0, .invariant, true, .constructors, .receiverArgument),
            (.value, .isInstance, 1, .invariant, true, .isInstance, .receiverArgument),
            (.value, .isInstance, 1, .invariant, false, .ordinary, .receiverArgument),
        ]
        for probe in probes {
            let plan = try #require(KClassMemberCallPolicy.plan(
                receiver: probe.receiver,
                member: probe.member,
                argumentCount: probe.argumentCount,
                projection: probe.projection,
                receiverNonNull: probe.receiverNonNull
            ))
            #expect(plan.action == probe.action)
            #expect(plan.argumentType == probe.argumentType)
        }
    }

    @Test
    func jsUsesOrdinaryExtensionsWithoutAssumingAJSBackend() throws {
        let ctx = makeContextFromSource("""
        package kotlin.js
        import kotlin.reflect.KClass
        class JsClass<T>
        class Model
        class Other
        val KClass<Model>.js: String get() = "ordinary property"
        fun KClass<Model>.js(): String = "ordinary function"
        fun fromLiteral(): String = Model::class.js
        fun fromValue(k: KClass<Model>): String = k.js
        fun fromSafeValue(k: KClass<Model>?): String? = k?.js
        fun invokeFunction(): String = Model::class.js()
        fun missing(k: KClass<Other>) = k.js
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"], "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func propertiesExtensionShadowingKeepsOrdinaryIsInstanceDiagnostics() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KClass
        val KClass<*>.properties: String get() = "user extension"
        fun fromValue(k: KClass<*>): String = k.properties
        fun fromClassLiteral(): String = Int::class.properties
        fun missingArgument(k: KClass<Int>): Boolean = k.isInstance()
        fun nullableReceiver(k: KClass<Int>?): Boolean = k.isInstance(42)
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count >= 2, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" }, "\(ctx.errorDiagnostics)")
    }
}

@Suite
struct ClassRefReceiverNullabilityTests {
    @Test
    func typedBoundaryPreservesResultsAndRejectsInvalidWire() {
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0, 0]) == false)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 1, 0]) == true)
        #expect(LeanParser.classRefReceiverCanBeNull([1, 1, 1, 0, 1, 0]) == false)
        #expect(LeanParser.classRefReceiverCanBeNull([]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 1, 0, 1, 1]) == nil)
        #expect(LeanParser.classRefReceiverCanBeNull([0, 0, 1, 0, 0, 0, 0]) == nil)
    }

    @Test
    func nonNullableBoundsIntersectionsAndStableFlowBindValueReceivers() throws {
        let ctx = try semaContext(from: """
        interface First
        interface Second
        fun <T : Any> bounded(value: T) = value::class
        fun <U : Any, T : U> transitive(value: T) = value::class
        fun <T> multiple(value: T) where T : First, T : Second = value::class
        fun <T> intersection(value: T & Any) = value::class
        fun <T> guarded(value: T) = if (value != null) value::class else null
        fun asserted(value: String?) = value!!::class
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.boundClassRefExprs.count == 6)
        for ref in sema.bindings.boundClassRefExprs {
            let target = try #require(sema.bindings.classRefTargetType(for: ref))
            let result = try #require(sema.bindings.exprType(for: ref))
            guard case let .classType(kClass) = sema.types.kind(of: result) else {
                Issue.record("Expected a KClass result")
                continue
            }
            #expect(kClass.classSymbol == sema.types.kClassInterfaceSymbol)
            #expect(kClass.args == [.out(target)])
        }
    }

    @Test(arguments: [
        "fun test(value: Any?) = value::class",
        "fun <T> test(value: T) = value::class",
        "fun <T : Any> test(value: T?) = value::class",
        "fun <U : Any?, T : U> test(value: T) = value::class",
        "fun <T> test(value: T) = if (value == null) value::class else null",
    ])
    func nullableValueReceiversReportDiagnostic(source: String) throws {
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-CLASS-REF-NULLABLE", containing: "class literal has a nullable type")],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.boundClassRefExprs.isEmpty)
    }

    @Test
    func cyclicUpperBoundsTerminateAndLeaveTheReceiverNullable() throws {
        let ctx = try semaContext(
            from: "fun <T : U, U : T> cyclic(value: T) = value::class",
            expecting: [.error("KSWIFTK-SEMA-CLASS-REF-NULLABLE")],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let function = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("cyclic")]))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        try #require(signature.typeParameterSymbols.count == 2)
        let parameters = signature.typeParameterSymbols
        for (parameter, successor) in zip(parameters, parameters.reversed()) {
            let bound = try #require(sema.symbols.typeParameterUpperBounds(for: parameter).first)
            guard case let .typeParam(target) = sema.types.kind(of: bound) else {
                Issue.record("Expected a type parameter as the cyclic bound")
                continue
            }
            #expect(target.symbol == successor)
        }
    }
}
