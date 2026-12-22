@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KClassMemberCallLeanMigrationTests {
    @Test func resolvesKnownMembersUsingTheCurrentInterner() {
        let interner = StringInterner()
        _ = interner.intern("unrelated")
        _ = interner.intern("isInstance")
        let knownNames = KnownCompilerNames(interner: interner)
        let probes: [(String, KClassMemberCallPolicy.Member)] = [
            ("java", .java), ("js", .js), ("javaClass", .javaClass),
            ("properties", .properties), ("objectInstance", .objectInstance),
            ("sealedSubclasses", .sealedSubclasses), ("constructors", .constructors),
        ]
        for (literal, member) in probes {
            #expect(KClassMemberCallPolicy.Member.resolve(interner.intern(literal), knownNames: knownNames) == member)
        }
        // The declared method is resolved by ordinary overload lookup.
        #expect(KClassMemberCallPolicy.Member.resolve(knownNames.isInstance, knownNames: knownNames) == nil)
        #expect(KClassMemberCallPolicy.Member.resolve(interner.intern("isinstance"), knownNames: knownNames) == nil)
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
