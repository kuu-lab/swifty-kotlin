@testable import CompilerCore
import Testing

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
