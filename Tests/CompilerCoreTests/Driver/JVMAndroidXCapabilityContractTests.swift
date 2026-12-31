@testable import CompilerCore
import Testing

struct JVMGlanceActivityTargetScalarTests {
    private let facade = "androidx/glance/action/StartActivityActionKt"
    private let name = "actionStartActivity"
    private let reified = "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let ordinary = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let defaults = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

    @Test func projectsDifferentRowTypesInOrderAndRetainsFirstMatches() throws {
        var trace: [String] = []
        func read<Value>(_ key: String, _ value: Value) -> Value {
            trace.append(key)
            return value
        }
        let scanned = LeanJVMGlanceActivityTargets.scan(
            ordinaryMethods: [0, 1, 2, 3, 4],
            defaultArgumentMethods: ["miss", "first", "second"],
            ordinaryOwner: { read("owner:\($0)", $0 == 1 ? "不正" : facade) },
            ordinaryName: { read("name:\($0)", name) },
            ordinaryDescriptor: { read("descriptor:\($0)", $0 == 0 || $0 == 3 ? ordinary : reified) },
            ordinaryIsStatic: { read("static:\($0)", $0 != 0) },
            defaultName: { read("defaultName:\($0)", name + "$default") },
            defaultDescriptor: { read("defaultDescriptor:\($0)", $0 == "miss" ? "()V" : defaults) }
        )
        let target = try #require(scanned)
        let selection = try #require(target.complete)
        #expect(selection.reified == 2)
        #expect(selection.ordinary == 3)
        #expect(selection.defaults == 1)
        var expected: [String] = []
        for index in 0 ..< 5 {
            expected += ["owner:\(index)", "name:\(index)", "descriptor:\(index)", "static:\(index)"]
        }
        for row in ["miss", "first", "second"] {
            expected += ["defaultName:\(row)", "defaultDescriptor:\(row)"]
        }
        #expect(trace == expected)
    }

    @Test func incompleteScanPreservesMissingIndices() throws {
        var defaultReads = 0
        let scanned = LeanJVMGlanceActivityTargets.scan(
            ordinaryMethods: [0],
            defaultArgumentMethods: [Int](),
            ordinaryOwner: { _ in facade },
            ordinaryName: { _ in name },
            ordinaryDescriptor: { _ in ordinary },
            ordinaryIsStatic: { _ in true },
            defaultName: { _ in defaultReads += 1; return name },
            defaultDescriptor: { _ in defaultReads += 1; return defaults }
        )
        let target = try #require(scanned)
        #expect(target.reifiedIndex == nil)
        #expect(target.ordinaryIndex == 0)
        #expect(target.defaultIndex == nil)
        #expect(target.complete == nil)
        #expect(defaultReads == 0)
    }
}

struct JVMGlanceCapabilityTests {
    private let facade = GlanceJVMCapabilities.facadeName
    private let reified = "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let ordinary = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
    private let defaults = "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

    private func method(_ owner: String, _ descriptor: String, name: String = "actionStartActivity", isStatic: Bool = true) -> JVMForeignMethod {
        JVMForeignMethod(owner: owner, name: name, descriptor: descriptor, parameters: [],
                         result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false)
    }

    private func info(_ name: String, methods: [JVMForeignMethod], kotlin: Bool,
                      defaultMethods: [JVMForeignMethod] = []) -> JVMClassInfo {
        var info = JVMClassInfo(name: name, flags: 1, superclass: nil, interfaces: [], methods: methods)
        info.hasKotlinMetadata = kotlin
        info.defaultArgumentMethods = defaultMethods
        return info
    }

    @Test func metadataGateAndReifiedMethodAreExact() {
        let index = JVMClasspathIndex()
        let exact = method(facade, reified)
        #expect(!index.isReifiedGlanceAction(exact))
        #expect(index.glanceActivityAction == nil)
        index.classes[facade] = info(facade, methods: [exact], kotlin: false)
        #expect(!index.isReifiedGlanceAction(exact))
        #expect(index.glanceActivityAction == nil)
        index.classes["other/Facade"] = info("other/Facade", methods: [], kotlin: true)
        index.classes[facade] = info(facade, methods: [exact], kotlin: true)
        #expect(index.isReifiedGlanceAction(exact))
        #expect(!index.isReifiedGlanceAction(method("other/Facade", reified)))
        #expect(!index.isReifiedGlanceAction(method(facade, reified, isStatic: false)))
        #expect(!index.isReifiedGlanceAction(method(facade, reified, name: "other")))
        #expect(!index.isReifiedGlanceAction(method(facade, ordinary)))
    }

    @Test func metadataEligibleFacadeStillUsesLeanFirstMatchForBothRoutes() {
        let index = JVMClasspathIndex()
        let exact = method(facade, reified)
        let first = method("other/First", ordinary)
        let second = method("other/Second", ordinary)
        let firstDefault = method("other/DefaultFirst", defaults, name: "actionStartActivity$default")
        let secondDefault = method("other/DefaultSecond", defaults, name: "actionStartActivity$default")
        index.classes[facade] = info(
            facade, methods: [first, exact, second], kotlin: true,
            defaultMethods: [firstDefault, secondDefault]
        )
        #expect(index.glanceActivityAction?.ordinary.owner == "other/First")
        #expect(index.glanceActivityAction?.defaults.owner == "other/DefaultFirst")
        index.classes[facade] = info(facade, methods: [first], kotlin: true, defaultMethods: [firstDefault])
        #expect(index.glanceActivityAction == nil)
    }
}

struct JVMWorkManagerCapabilityTests {
    private let facade = WorkManagerJVMCapabilities.facadeName
    private let builder = WorkManagerJVMCapabilities.builderName

    private func method(owner: String, name: String, descriptor: String, isStatic: Bool) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: owner, name: name, descriptor: descriptor, parameters: [],
            result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false
        )
    }

    private func info(_ name: String, methods: [JVMForeignMethod], kotlin: Bool = false) -> JVMClassInfo {
        var info = JVMClassInfo(name: name, flags: 1, superclass: nil, interfaces: [], methods: methods)
        info.hasKotlinMetadata = kotlin
        return info
    }

    @Test func capabilityRequiresKotlinFacadeAndExactStaticOwnerSignature() {
        let index = JVMClasspathIndex()
        let descriptor = "()Landroidx/work/OneTimeWorkRequest$Builder;"
        let exact = method(owner: facade, name: "OneTimeWorkRequestBuilder", descriptor: descriptor, isStatic: true)
        let wrongOwner = method(owner: "other/Facade", name: exact.name, descriptor: descriptor, isStatic: true)
        let instance = method(owner: facade, name: exact.name, descriptor: descriptor, isStatic: false)
        let wrongName = method(owner: facade, name: "other", descriptor: descriptor, isStatic: true)
        let wrongDescriptor = method(owner: facade, name: exact.name, descriptor: "()V", isStatic: true)
        let capability = WorkManagerJVMCapabilities.reifiedBuilder
        #expect(!capability.isAvailable(using: index.matchesClasspathCapabilityProbe))
        index.classes["other/Facade"] = info("other/Facade", methods: [], kotlin: true)
        index.classes[facade] = info(facade, methods: [exact], kotlin: false)
        #expect(!capability.isAvailable(using: index.matchesClasspathCapabilityProbe))
        #expect(!index.isReifiedWorkBuilder(exact))
        #expect(index.matchesClasspathCapabilityProbe(.classFile(name: facade, requiresKotlinMetadata: false)))
        index.classes[facade] = info(facade, methods: [wrongOwner, instance, wrongName, wrongDescriptor], kotlin: true)
        #expect(!capability.isAvailable(using: index.matchesClasspathCapabilityProbe))
        #expect(!index.isReifiedWorkBuilder(wrongOwner))
        #expect(!index.isReifiedWorkBuilder(instance))
        #expect(!index.isReifiedWorkBuilder(wrongName))
        #expect(!index.isReifiedWorkBuilder(wrongDescriptor))
        index.classes[facade] = info(facade, methods: [wrongOwner, exact], kotlin: true)
        #expect(capability.isAvailable(using: index.matchesClasspathCapabilityProbe))
        #expect(index.isReifiedWorkBuilder(exact))
        #expect(index.oneTimeWorkRequestConstructor == nil)
    }

    @Test func firstEligibleConstructorRemainsSelected() {
        let index = JVMClasspathIndex()
        let entry = method(owner: facade, name: "OneTimeWorkRequestBuilder",
                           descriptor: "()Landroidx/work/OneTimeWorkRequest$Builder;", isStatic: true)
        index.classes[facade] = info(facade, methods: [entry], kotlin: true)
        var protected = method(owner: builder, name: "<init>", descriptor: "(Ljava/lang/Class;)V", isStatic: false)
        protected.isProtected = true
        let wrong = method(owner: builder, name: "<init>", descriptor: "()V", isStatic: false)
        var first = method(owner: builder, name: "<init>", descriptor: "(Ljava/lang/Class;)V", isStatic: false)
        first.isFinal = true
        let second = method(owner: builder, name: "<init>", descriptor: "(Ljava/lang/Class;)V", isStatic: false)
        index.classes[builder] = info(builder, methods: [protected, wrong, first, second])
        #expect(index.oneTimeWorkRequestConstructor?.isFinal == true)
        #expect(index.oneTimeWorkRequestConstructor?.descriptor == "(Ljava/lang/Class;)V")
        index.classes[facade] = info(facade, methods: [entry], kotlin: false)
        #expect(index.oneTimeWorkRequestConstructor == nil)
    }
}
