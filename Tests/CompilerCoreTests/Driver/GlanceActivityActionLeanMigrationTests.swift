import Testing
@testable import CompilerCore

@Suite("Glance activity action Lean migration")
struct GlanceActivityActionLeanMigrationTests {
    private let owner = "androidx/glance/action/StartActivityActionKt"
    private let ordinaryDescriptor = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let reifiedDescriptor = "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let defaultDescriptor = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

    private func method(
        name: String,
        descriptor: String,
        parameters: [JVMValueType] = [],
        result: JVMValueType? = nil,
        isStatic: Bool = true
    ) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: owner,
            name: name,
            descriptor: descriptor,
            parameters: parameters,
            result: result ?? .reference("androidx/glance/action/Action", nullable: false),
            isStatic: isStatic,
            isInterface: false,
            isAbstract: false
        )
    }

    private func reified(isStatic: Bool = true, descriptor: String? = nil) -> JVMForeignMethod {
        method(
            name: "actionStartActivity",
            descriptor: descriptor ?? reifiedDescriptor,
            parameters: [.reference("androidx/glance/action/ActionParameters", nullable: false)],
            isStatic: isStatic
        )
    }

    private func ordinary(descriptor: String? = nil) -> JVMForeignMethod {
        method(
            name: "actionStartActivity",
            descriptor: descriptor ?? ordinaryDescriptor,
            parameters: [
                .reference("java/lang/Class", nullable: false),
                .reference("androidx/glance/action/ActionParameters", nullable: false),
            ]
        )
    }

    private func defaults(descriptor: String? = nil) -> JVMForeignMethod {
        method(
            name: "actionStartActivity$default",
            descriptor: descriptor ?? defaultDescriptor,
            parameters: [
                .reference("java/lang/Class", nullable: false),
                .reference("androidx/glance/action/ActionParameters", nullable: false),
                .int,
                .reference("java/lang/Object", nullable: true),
            ]
        )
    }

    private func scan(
        _ ordinaryMethods: [JVMForeignMethod],
        _ defaultMethods: [JVMForeignMethod]
    ) throws -> JVMGlanceActivityTargetScan {
        try #require(LeanParser.glanceActivityActionTargetScan(
            ordinaryMethods: ordinaryMethods,
            defaultArgumentMethods: defaultMethods
        ))
    }

    @Test("Selects exact reified, ordinary, and default targets despite distractors")
    func selectsExactTargets() throws {
        let unrelated = method(name: "actionStartWork", descriptor: "()V", result: .unit)
        let instanceReified = reified(isStatic: false)
        let wrongOrdinary = ordinary(descriptor: "(Ljava/lang/Class;)Landroidx/glance/action/Action;")
        let ordinary = ordinary()
        let reified = reified()
        let wrongDefault = defaults(descriptor: "(Ljava/lang/Class;I)Landroidx/glance/action/Action;")
        let defaults = defaults()

        let result = try scan([unrelated, instanceReified, wrongOrdinary, ordinary, reified], [wrongDefault, defaults])
        #expect(result.reifiedIndex == 4)
        #expect(result.ordinaryIndex == 3)
        #expect(result.defaultIndex == 1)
        #expect(result.complete?.reified == 4)
        #expect(result.complete?.ordinary == 3)
        #expect(result.complete?.defaults == 1)
    }

    @Test("Missing reified target suppresses the whole injection")
    func missingReifiedSuppressesInjection() throws {
        let result = try scan([ordinary()], [defaults()])
        #expect(result.reifiedIndex == nil)
        #expect(result.ordinaryIndex == 0)
        #expect(result.defaultIndex == 0)
        #expect(result.complete == nil)
    }

    @Test("Missing ordinary or default targets suppress the complete selection")
    func missingOrdinaryOrDefaultTargets() throws {
        let missingOrdinary = try scan([reified()], [defaults()])
        #expect(missingOrdinary.reifiedIndex == 0)
        #expect(missingOrdinary.ordinaryIndex == nil)
        #expect(missingOrdinary.defaultIndex == 0)
        #expect(missingOrdinary.complete == nil)

        let missingDefault = try scan([reified(), ordinary()], [])
        #expect(missingDefault.reifiedIndex == 0)
        #expect(missingDefault.ordinaryIndex == 1)
        #expect(missingDefault.defaultIndex == nil)
        #expect(missingDefault.complete == nil)
    }

    @Test("Signature mismatches are reported as missing targets")
    func signatureMismatchesAreMissing() throws {
        for candidate in [
            reified(descriptor: ordinaryDescriptor),
            reified(isStatic: false),
        ] {
            let result = try scan([candidate, ordinary()], [defaults()])
            #expect(result.reifiedIndex == nil)
            #expect(result.complete == nil)
        }

        for candidate in [
            ordinary(descriptor: reifiedDescriptor),
            ordinary(descriptor: "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)V"),
        ] {
            let result = try scan([reified(), candidate], [defaults()])
            #expect(result.reifiedIndex != nil)
            #expect(result.ordinaryIndex == nil)
            #expect(result.complete == nil)
        }

        for candidate in [
            defaults(descriptor: ordinaryDescriptor),
            defaults(descriptor: "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;I)Landroidx/glance/action/Action;"),
        ] {
            let result = try scan([reified(), ordinary()], [candidate])
            #expect(result.reifiedIndex != nil)
            #expect(result.ordinaryIndex != nil)
            #expect(result.defaultIndex == nil)
            #expect(result.complete == nil)
        }
    }

    @Test("Concrete activity with explicit parameters chooses the ordinary ABI")
    func explicitParametersChooseOrdinary() throws {
        let plan = try #require(LeanParser.glanceActivityActionCallPlan(
            hasTypeArgument: true,
            isConcreteClass: true,
            hasParametersArgument: true
        ))
        #expect(!plan.requiresDiagnostic)
        #expect(plan.route == .ordinary)
        #expect(plan.arguments == [.activity, .explicitParameters])
        #expect(plan.mask == 0)
    }

    @Test("Concrete activity without parameters chooses the default ABI and omits bit one")
    func omittedParametersChooseDefaultMask() throws {
        let plan = try #require(LeanParser.glanceActivityActionCallPlan(
            hasTypeArgument: true,
            isConcreteClass: true,
            hasParametersArgument: false
        ))
        #expect(!plan.requiresDiagnostic)
        #expect(plan.route == .default)
        #expect(plan.arguments == [.activity, .zeroParameters, .defaultMask, .zeroMarker])
        #expect(plan.mask == 2)
        #expect(plan.mask & 1 == 0)
    }

    @Test("Missing or non-class type arguments require the concrete activity diagnostic")
    func invalidTypeArgumentsRequireDiagnostic() throws {
        for input in [
            (hasTypeArgument: false, isConcreteClass: false, hasParametersArgument: false),
            (hasTypeArgument: true, isConcreteClass: false, hasParametersArgument: false),
            (hasTypeArgument: true, isConcreteClass: false, hasParametersArgument: true),
        ] {
            let plan = try #require(LeanParser.glanceActivityActionCallPlan(
                hasTypeArgument: input.hasTypeArgument,
                isConcreteClass: input.isConcreteClass,
                hasParametersArgument: input.hasParametersArgument
            ))
            #expect(plan.requiresDiagnostic)
            #expect(plan.route == .none)
            #expect(plan.arguments.isEmpty)
        }
    }
}
