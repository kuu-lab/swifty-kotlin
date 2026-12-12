@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KClassMemberCallLeanMigrationTests {
    @Test
    func leanPlanMatchesPreviousDispatchAcrossCallShapes() throws {
        let receivers: [KClassMemberCallPolicy.Receiver] = [.classLiteral, .value]
        let members: [KClassMemberCallPolicy.Member] = [
            .other, .java, .js, .javaClass, .properties, .objectInstance,
            .sealedSubclasses, .constructors, .isInstance,
        ]
        let projections: [KClassMemberCallPolicy.Projection] = [
            .invariant, .covariant, .contravariant, .star, .unknown,
        ]

        for receiver in receivers {
            for member in members {
                for argumentCount in 0...3 {
                    for projection in projections {
                        for receiverNonNull in [false, true] {
                            let actual = try #require(KClassMemberCallPolicy.plan(
                                receiver: receiver,
                                member: member,
                                argumentCount: argumentCount,
                                projection: projection,
                                receiverNonNull: receiverNonNull
                            ))
                            #expect(actual == previousPlan(
                                receiver: receiver,
                                member: member,
                                argumentCount: argumentCount,
                                projection: projection,
                                receiverNonNull: receiverNonNull
                            ), "\(receiver) \(member) args=\(argumentCount) \(projection) nonnull=\(receiverNonNull)")
                        }
                    }
                }
            }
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

    private func previousPlan(
        receiver: KClassMemberCallPolicy.Receiver,
        member: KClassMemberCallPolicy.Member,
        argumentCount: Int,
        projection: KClassMemberCallPolicy.Projection,
        receiverNonNull: Bool
    ) -> KClassMemberCallPolicy.Plan {
        let action: KClassMemberCallPolicy.Action
        if member == .isInstance {
            action = receiver == .value && argumentCount == 1 && receiverNonNull && projection == .invariant
                ? .isInstance : .ordinary
        } else if argumentCount != 0 {
            action = .ordinary
        } else {
            switch member {
            case .java: action = .java
            case .js: action = .js
            case .javaClass: action = .javaClass
            case .properties: action = .properties
            case .objectInstance: action = .objectInstance
            case .sealedSubclasses: action = .sealedSubclasses
            case .constructors: action = .constructors
            case .other, .isInstance: action = .ordinary
            }
        }
        let nativeProperty = action == .objectInstance || action == .sealedSubclasses || action == .constructors
        let argumentType: KClassMemberCallPolicy.ArgumentType =
            receiver == .value && nativeProperty && projection == .contravariant ? .any : .receiverArgument
        return KClassMemberCallPolicy.Plan(action: action, argumentType: argumentType)
    }
}
