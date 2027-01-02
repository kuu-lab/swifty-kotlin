@testable import CompilerCore
import Foundation
import Testing

struct CoroutineClasspathNominalPolicyTests {
    @Test func onlyExactCoroutineNominalsChangePresentation() {
        for name in ["kotlinx/coroutines/NonCancellable", "fixture/NonCancellable", "kotlinx/coroutines/Other"] {
            for superclass in ["kotlin/coroutines/AbstractCoroutineContextElement", "java/lang/Object", nil] {
                for isObject in [false, true] {
                    var info = JVMClassInfo(name: name, flags: 1, superclass: superclass, interfaces: [], methods: [])
                    info.isKotlinObject = isObject
                    let expected = !(name == "kotlinx/coroutines/NonCancellable" && isObject
                        && superclass == "kotlin/coroutines/AbstractCoroutineContextElement")
                    #expect(JVMFrameworkClasspathExposureRules.allowsNominalCompanion(info) == expected)
                }
            }
        }
    }
}

struct CoroutineClasspathProjectionTests {
    @Test func coroutineContextPropertySelectionAndSourceAuthority() throws {
        let rule = CoroutineClasspathLibrary.contextIsActive
        let classpath = JVMClasspathIndex()
        let sourceManager = SourceManager()
        #expect(try rule.register(in: classpath, sourceManager: sourceManager) == nil)
        #expect(!classpath.projectsCoroutineContextIsActive)

        let descriptor = "(Lkotlin/coroutines/CoroutineContext;)Z"
        let receiver = "kotlin.coroutines.CoroutineContext"
        func addProvider(owner: String, name: String = "isActive",
                         receiverType: String = "kotlin.coroutines.CoroutineContext",
                         abi: String = "(Lkotlin/coroutines/CoroutineContext;)Z",
                         resultType: String = "kotlin.Boolean",
                         typeParameters: [JVMKotlinCallableTypeParameter] = []) {
            let getter = JVMForeignMethod(owner: owner, name: name, descriptor: abi,
                parameters: [.reference("kotlin/coroutines/CoroutineContext", nullable: false)],
                result: .boolean, isStatic: true, isInterface: false, isAbstract: false)
            let property = JVMKotlinTopLevelProperty(name: name, typeParameters: typeParameters,
                receiver: receiverType, result: resultType,
                getterName: getter.name, getterDescriptor: getter.descriptor)
            var info = JVMClassInfo(name: owner, flags: 1, superclass: nil, interfaces: [], methods: [getter])
            info.kotlinTopLevelProperties = [(property, getter)]
            classpath.classes[owner] = info
        }
        addProvider(owner: "fixture/Facade")
        addProvider(owner: "kotlinx/coroutines/BadName", name: "other")
        addProvider(owner: "kotlinx/coroutines/BadReceiver", receiverType: "fixture.Context")
        addProvider(owner: "kotlinx/coroutines/BadDescriptor", abi: "()Z")
        // A value class wrapping Boolean can have the exact same JVM getter ABI,
        // yet must retain its ordinary metadata-owned logical property.
        addProvider(owner: "kotlinx/coroutines/BadValueClass", resultType: "kotlinx.coroutines.Flag")
        addProvider(owner: "kotlinx/coroutines/BadNullable", resultType: "kotlin.Boolean?")
        addProvider(owner: "kotlinx/coroutines/BadGeneric",
            typeParameters: [.init(name: "T", bounds: [])])
        #expect(rule.select(in: classpath) == nil)
        for info in classpath.classes.values {
            for entry in info.kotlinTopLevelProperties {
                #expect(!JVMFrameworkClasspathExposureRules.replacesImportedProperty(entry.source, getter: entry.getter))
            }
        }

        addProvider(owner: "kotlinx/coroutines/ZFacade", receiverType: receiver, abi: descriptor)
        addProvider(owner: "kotlinx/coroutines/AFacade", receiverType: receiver, abi: descriptor)
        let selected = try #require(rule.select(in: classpath))
        #expect(selected.owner == "kotlinx/coroutines/AFacade")
        #expect(selected.descriptor == descriptor)
        let facade = try #require(classpath.classes[selected.owner])
        let property = try #require(facade.kotlinTopLevelProperties.first)
        #expect(JVMFrameworkClasspathExposureRules.replacesImportedProperty(property.source, getter: property.getter))
        let colliding = SourceManager()
        let fake = colliding.addFile(path: rule.path, contents: Data(rule.source.utf8))
        #expect(throws: JVMClassReader.Invalid.self) {
            try rule.register(in: classpath, sourceManager: colliding)
        }
        #expect(colliding.jvmProvenance(of: fake) == nil)
        #expect(!classpath.projectsCoroutineContextIsActive)

        let registration = try rule.register(in: classpath, sourceManager: sourceManager)
        let registered = try #require(registration)
        #expect(registered.getter.owner == selected.owner)
        #expect(classpath.projectsCoroutineContextIsActive)
        #expect(classpath.pluginFile(for: rule.key) == registered.file)
        #expect(sourceManager.jvmProvenance(of: registered.file) == .importedProjection)
        #expect(sourceManager.origin(of: registered.file) == .residualStdlib)
        #expect(try rule.register(in: classpath, sourceManager: sourceManager)?.file == registered.file)
        #expect(rule.source == "package kotlinx.coroutines\nval kotlin.coroutines.CoroutineContext.isActive: Boolean get() = null!!\n")
    }
}
