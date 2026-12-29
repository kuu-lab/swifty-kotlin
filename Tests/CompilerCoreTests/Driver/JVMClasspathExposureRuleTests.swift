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
