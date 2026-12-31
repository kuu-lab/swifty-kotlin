import Foundation
@testable import CompilerCore
import Testing

struct JVMClassfileAccessDecisionTests {
    private func plan(
        _ access: UInt16, kotlin: Bool = false, metro: Bool = false,
        name: String = "m", descriptor: String = "()V"
    ) throws -> LeanJVMClassfileAccess.Decision {
        try #require(LeanJVMClassfileAccess.plan(
            access: access,
            hasKotlinMetadata: kotlin,
            hasMetroAnnotation: metro,
            owner: "x/C",
            name: name,
            descriptor: descriptor
        ))
    }

    @Test func ordinaryVisibilityAndSyntheticFlags() throws {
        let publicMethod = try plan(0x0001)
        #expect(publicMethod.includes(hasProvidesAnnotation: false))
        #expect(!publicMethod.isPackagePrivate)
        let packageMethod = try plan(0)
        #expect(packageMethod.isPackagePrivate)
        #expect(packageMethod.includes(hasProvidesAnnotation: false))
        let synthetic = try plan(0x1001, kotlin: true)
        #expect(synthetic.isKotlinMetadataSynthetic)
        #expect(synthetic.includes(hasProvidesAnnotation: false))
        let bridge = try plan(0x1041, kotlin: true)
        #expect(!bridge.isKotlinMetadataSynthetic)
        let excluded = try plan(0x1001)
        #expect(!excluded.includes(hasProvidesAnnotation: false))
    }

    @Test func defaultArgumentsAndSyntheticConstructors() throws {
        let defaults = try plan(0x1009, kotlin: true, name: "m$default")
        #expect(defaults.isDefaultArgumentMethod)
        #expect(!defaults.isKotlinMetadataSynthetic)
        let constructor = try plan(
            0x1001, kotlin: true, name: "<init>",
            descriptor: "(Lkotlin/jvm/internal/DefaultConstructorMarker;)V"
        )
        #expect(constructor.isSyntheticConstructor)
        #expect(!constructor.isKotlinMetadataSynthetic)
        let ordinary = try plan(0x0001, kotlin: true, name: "<init>")
        #expect(!ordinary.isSyntheticConstructor)
    }

    @Test func metroProvidedAnnotationChangesOnlyTheSelectedDecision() throws {
        let privateMethod = try plan(0x0002, metro: true)
        #expect(!privateMethod.isMetroAccessor(hasProvidesAnnotation: false))
        #expect(privateMethod.isMetroAccessor(hasProvidesAnnotation: true))
        #expect(!privateMethod.includes(hasProvidesAnnotation: false))
        #expect(privateMethod.includes(hasProvidesAnnotation: true))

        let constructor = try plan(0x0002, metro: true, name: "<init>")
        #expect(constructor.isMetroAccessor(hasProvidesAnnotation: false))
        #expect(constructor.isMetroAccessor(hasProvidesAnnotation: true))

        let initializer = try plan(0x0001, metro: true, name: "<clinit>")
        #expect(!initializer.includes(hasProvidesAnnotation: false))
        #expect(!initializer.includes(hasProvidesAnnotation: true))
    }
}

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

    @Test func reifiedAndroidXExclusionsPreservePlannerMetadataAndStaticContracts() {
        let index = JVMClasspathIndex()
        let fixtures: [(owner: String, name: String, descriptor: String, requiresStatic: Bool)] = [
            ("androidx/core/content/ContextKt", "getSystemService", "(Landroid/content/Context;)Ljava/lang/Object;", true),
            ("androidx/activity/ActivityViewModelLazyKt", "viewModels", "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;", false),
            ("androidx/hilt/navigation/compose/HiltViewModelKt", "hiltViewModel", "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;", false),
        ]
        for fixture in fixtures {
            for metadata in [false, true] {
                for owner in [fixture.owner, "unrelated/Facade"] {
                    var info = JVMClassInfo(name: owner, flags: 1, superclass: nil, interfaces: [], methods: [])
                    info.hasKotlinMetadata = metadata
                    index.classes[owner] = info
                    for isStatic in [false, true] {
                        for name in [fixture.name, "unrelated"] {
                            for descriptor in [fixture.descriptor, "()V"] {
                                let method = JVMForeignMethod(owner: owner, name: name, descriptor: descriptor,
                                    parameters: [], result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false)
                                #expect(index.isExcludedByFrameworkClasspathRules(method)
                                    == (metadata && owner == fixture.owner && name == fixture.name
                                        && descriptor == fixture.descriptor && (!fixture.requiresStatic || isStatic)))
                            }
                        }
                    }
                }
            }
        }
        let hiltOwner = "androidx/hilt/navigation/compose/HiltViewModelKt"
        var hilt = JVMClassInfo(name: hiltOwner, flags: 1, superclass: nil, interfaces: [], methods: [])
        hilt.hasKotlinMetadata = true
        index.classes[hiltOwner] = hilt
        let keyed = JVMForeignMethod(owner: hiltOwner, name: "hiltViewModel",
            descriptor: "(Landroidx/lifecycle/ViewModelStoreOwner;Ljava/lang/String;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;",
            parameters: [], result: .unit, isStatic: true, isInterface: false, isAbstract: false)
        #expect(!index.isExcludedByFrameworkClasspathRules(keyed))
        #expect(!LegacyPlugin().excludesJVMClasspathMethod(keyed, hasKotlinMetadata: true))
    }

    @Test func metroExclusionsPreserveStaticMarkersWithoutKotlinMetadataRequirement() {
        for marker in [JVMMetro.implementation, JVMMetro.provider, JVMMetro.graph, "Lother/Marker;"] {
            var info = JVMClassInfo(name: "test/Generated", flags: 1, superclass: nil, interfaces: [], methods: [])
            info.annotations = [JVMAnnotation(descriptor: marker)]
            #expect(JVMFrameworkClasspathExposureRules.excludesClasspathClass(info)
                == (marker == JVMMetro.implementation || marker == JVMMetro.provider))
            #expect(!LegacyPlugin().excludesJVMClasspathClass(info))
        }
        let index = JVMClasspathIndex()
        for metadata in [false, true] {
            for owner in [JVMMetro.facade, "test/Other"] {
                var info = JVMClassInfo(name: owner, flags: 1, superclass: nil, interfaces: [], methods: [])
                info.hasKotlinMetadata = metadata
                index.classes[owner] = info
                for name in ["createGraph", "createGraphFactory", "other"] {
                    for isStatic in [false, true] {
                        for isSynthetic in [false, true] {
                            for invokeMarker in [false, true] {
                                var method = JVMForeignMethod(owner: owner, name: name, descriptor: "()V",
                                    parameters: [], result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false)
                                method.isSynthetic = isSynthetic
                                if invokeMarker { method.annotations = [JVMAnnotation(descriptor: JVMMetro.invoke)] }
                                let facadeEntry = owner == JVMMetro.facade && name != "other" && isSynthetic
                                #expect(index.isExcludedByFrameworkClasspathRules(method) == (isStatic && (facadeEntry || invokeMarker)))
                            }
                        }
                    }
                }
            }
        }
    }
}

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
