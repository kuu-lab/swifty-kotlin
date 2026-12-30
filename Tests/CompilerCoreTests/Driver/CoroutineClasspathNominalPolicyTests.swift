@testable import CompilerCore
import Testing

struct CoroutineClasspathNominalPolicyTests {
    @Test func onlyExactCoroutineNominalsChangePresentation() {
        #expect(JVMFrameworkClasspathExposureRules.coveredLibraryNominals == ["kotlinx/coroutines/CoroutineDispatcher"])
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
