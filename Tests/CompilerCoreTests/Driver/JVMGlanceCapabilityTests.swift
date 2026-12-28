@testable import CompilerCore
import Testing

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
