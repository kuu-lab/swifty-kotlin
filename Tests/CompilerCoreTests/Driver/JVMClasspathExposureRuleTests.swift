@testable import CompilerCore
import Testing

struct JVMClasspathExposureRuleTests {
    private struct LegacyPlugin: CompilerPlugin {
        let id = "legacy"
    }

    @Test func defaultEmptyAndDeclaredFrameworkOrder() {
        let legacy: any CompilerPlugin = LegacyPlugin()
        #expect(legacy.jvmClasspathExposureRules.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathExposureRules.isEmpty })
        #expect(JVMFrameworkClasspathExposureRules.ordered == [
            JVMClasspathExposureRule(methodProbe: GlanceJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true),
            JVMClasspathExposureRule(methodProbe: WorkManagerJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true),
        ])
    }

    @Test func dispatchedExclusionsAgreeWithExistingFrameworkChecks() {
        let index = JVMClasspathIndex()
        let probes = [GlanceJVMCapabilities.reifiedMethod, WorkManagerJVMCapabilities.reifiedMethod]
        for probe in probes {
            guard case let .method(owner, name, descriptor, _) = probe else {
                Issue.record("Expected framework method marker")
                continue
            }
            for metadata in [false, true] {
                for actualOwner in [owner, "other/Facade"] {
                    var info = JVMClassInfo(name: actualOwner, flags: 1, superclass: nil, interfaces: [], methods: [])
                    info.hasKotlinMetadata = metadata
                    index.classes[actualOwner] = info
                    for isStatic in [false, true] {
                        for actualName in [name, "other"] {
                            for actualDescriptor in [descriptor, "()V"] {
                                let method = JVMForeignMethod(
                                    owner: actualOwner, name: actualName, descriptor: actualDescriptor,
                                    parameters: [], result: .unit,
                                    isStatic: isStatic, isInterface: false, isAbstract: false
                                )
                                let expected = index.isReifiedGlanceAction(method) || index.isReifiedWorkBuilder(method)
                                #expect(index.isExcludedByFrameworkClasspathRules(method) == expected)
                                #expect(expected == (metadata && actualOwner == owner && isStatic && actualName == name && actualDescriptor == descriptor))
                            }
                        }
                    }
                }
            }
        }
    }
}
