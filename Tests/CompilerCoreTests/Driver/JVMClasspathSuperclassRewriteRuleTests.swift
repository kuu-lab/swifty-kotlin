import Foundation
@testable import CompilerCore
import Testing

struct JVMClasspathSuperclassRewriteRuleTests {
    private struct LegacyPlugin: CompilerPlugin {
        let id = "legacy"
    }

    @Test func exactJavaHierarchyTargetsMatchBeforeLookupWithoutChangingOtherPolicies() {
        let index = JVMClasspathIndex()
        func add(_ name: String, superclass: String? = nil, interfaces: [String] = []) {
            index.classes[name] = JVMClassInfo(name: name, flags: 1, superclass: superclass,
                                               interfaces: interfaces, methods: [])
        }
        add("fixture/Leaf", superclass: "fixture/Parent", interfaces: ["fixture/Cycle"])
        add("fixture/Parent", interfaces: ["fixture/MissingTarget"])
        add("fixture/Cycle", interfaces: ["fixture/Leaf"])
        #expect(index.inheritsJavaType("fixture/Leaf", "fixture/Leaf"))
        #expect(index.inheritsJavaType("fixture/Leaf", "fixture/Parent"))
        #expect(index.inheritsJavaType("fixture/Leaf", "fixture/MissingTarget"))
        #expect(index.inheritsJavaType("fixture/MissingTarget", "fixture/MissingTarget"))
        #expect(!index.inheritsJavaType("fixture/Leaf", "fixture/Unrelated"))
        #expect(!index.inheritsJavaType("fixture/MissingTarget", "fixture/Parent"))

        let concurrent = "java/util/concurrent/ConcurrentMap"
        #expect(index.inheritsJavaType(concurrent, concurrent))
        #expect(!index.isJavaConcurrentMapClass(concurrent))
        add("fixture/Concurrent", interfaces: [concurrent])
        #expect(index.inheritsJavaType("fixture/Concurrent", concurrent))
        #expect(index.isJavaConcurrentMapClass("fixture/Concurrent"))
        #expect(index.isJavaCollectionOrMapClass("java/util/Collection"))
        #expect(!index.isJavaCollectionOrMapClass(concurrent))
    }

    @Test func defaultEmptyAndOnlyDeclaredWorkManagerRule() {
        let legacy: any CompilerPlugin = LegacyPlugin()
        #expect(legacy.jvmClasspathSuperclassRewriteRules.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathSuperclassRewriteRules.isEmpty })
        #expect(JVMFrameworkClasspathExposureRules.superclassRewrites == [WorkManagerJVMCapabilities.superclassRewrite])
    }

    @Test func boundedOwnerResultRulesRetainExactClassfileContract() {
        let legacy: any CompilerPlugin = LegacyPlugin()
        #expect(legacy.jvmClasspathOwnerResultRules.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathOwnerResultRules.isEmpty })
        #expect(JVMFrameworkClasspathExposureRules.ownerResultRules == [WorkManagerJVMCapabilities.ownerResult])
        let owner = "androidx/work/WorkRequest$Builder"
        let cases: [(String?, String?)] = [
            (nil, nil), ("", nil), ("()TB;", "B"), ("(Ljava/lang/Object;)TW;", "W"),
            ("<T:Ljava/lang/Object;>(TT;)TB;", "B"), ("()TX;", nil),
            ("(TB;)Ljava/lang/Object;", nil), ("()TB;^Ljava/lang/Exception;", nil),
            ("()TBB;", nil), ("TB;", nil), ("()Tw;", nil), ("()TW", nil),
        ]
        for actualOwner in [owner, "other/Builder", "androidx/work/OneTimeWorkRequest$Builder"] {
            for (signature, expected) in cases {
                #expect(JVMFrameworkClasspathExposureRules.ownerResultParameter(owner: actualOwner, signature: signature)
                        == (actualOwner == owner ? expected : nil))
            }
        }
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

    @Test func lifecycleArgumentRewriteIsExactAndPreservesOrder() {
        let parent = "androidx/activity/result/contract/ActivityResultContract"
        #expect(LegacyPlugin().jvmClasspathSupertypeArgumentRewriteRules.isEmpty)
        #expect(CompilerPluginRegistry.builtins.allSatisfy { $0.jvmClasspathSupertypeArgumentRewriteRules.isEmpty })
        #expect(JVMFrameworkClasspathExposureRules.supertypeArgumentRewrites == [
            JVMClasspathSupertypeArgumentRewriteRule(parent: parent, replacements: ["java.lang.Void?": "kotlin.Nothing?"])
        ])
        let cases: [(arguments: [String], expected: [String])] = [
            ([], []),
            (["java.lang.Void?"], ["kotlin.Nothing?"]),
            (["kotlin.String", "java.lang.Void?"], ["kotlin.String", "kotlin.Nothing?"]),
            (["java.lang.Void?", "java.lang.Void", "java.lang.Void?"], ["kotlin.Nothing?", "java.lang.Void", "kotlin.Nothing?"]),
            (["List<java.lang.Void?>", "kotlin.Nothing?"], ["List<java.lang.Void?>", "kotlin.Nothing?"]),
        ]
        for fixture in cases {
            #expect(JVMFrameworkClasspathExposureRules.rewriteSupertypeArguments(parent: parent, arguments: fixture.arguments) == fixture.expected)
            #expect(JVMFrameworkClasspathExposureRules.rewriteSupertypeArguments(parent: "other/ActivityResultContract", arguments: fixture.arguments) == nil)
        }
    }
}
