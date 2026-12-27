import Foundation
@testable import CompilerCore
import Testing

struct JVMClasspathSuperclassRewriteRuleTests {
    private struct LegacyPlugin: CompilerPlugin {
        let id = "legacy"
    }

    @Test func defaultEmptyAndOnlyDeclaredWorkManagerRule() {
        let legacy: any CompilerPlugin = LegacyPlugin()
        #expect(legacy.jvmClasspathSuperclassRewriteRules.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathSuperclassRewriteRules.isEmpty })
        #expect(JVMFrameworkClasspathExposureRules.superclassRewrites == [WorkManagerJVMCapabilities.superclassRewrite])
    }

    @Test func exactSignatureFragmentRetainsOldSuperclassDecision() {
        let index = JVMClasspathIndex()
        let parent = "androidx/work/WorkRequest$Builder"
        let builder = "androidx/work/OneTimeWorkRequest$Builder"
        let request = "androidx/work/OneTimeWorkRequest"
        let fragment = "L\(parent)<L\(builder);L\(request);>;"
        let signatures: [String?] = [nil, "", fragment, "prefix" + fragment + "suffix",
                                     fragment.replacingOccurrences(of: request, with: "other/Request")]
        for actualParent in [parent, "other/Parent"] {
            for actualChild in [builder, "other/Child"] {
                for signature in signatures {
                    var info = JVMClassInfo(name: actualChild, flags: 1, superclass: nil, interfaces: [], methods: [])
                    info.genericSignature = signature
                    let expected = actualParent == parent && actualChild == builder
                        && signature?.contains(fragment) == true
                        ? "`androidx`.`work`.`WorkRequest`.`Builder`<`androidx`.`work`.`OneTimeWorkRequest`.`Builder`, `androidx`.`work`.`OneTimeWorkRequest`>()"
                        : nil
                    #expect(index.frameworkSuperclassReference(actualParent, child: info) == expected)
                }
            }
        }
    }
}
