#if canImport(Testing)
@testable import CompilerCore
import Testing

struct JVMClassfileAccessLeanMigrationTests {
    @Test
    func visibilitySyntheticBridgeAndMetadataMatrix() throws {
        func included(_ access: Int, kotlin: Bool, name: String = "method") -> Bool {
            let bits = decision(access, kotlin: kotlin, metro: false, owner: "example/Owner", name: name, descriptor: "()V")
            return bits & (1 << 13) != 0
        }
        #expect(included(0x0001, kotlin: false))
        #expect(included(0x0004, kotlin: false))
        #expect(included(0x0000, kotlin: false))
        #expect(!included(0x0002, kotlin: false))
        #expect(included(0x0000, kotlin: true, name: "<init>"))
        #expect(!included(0x1001, kotlin: false))
        #expect(included(0x1001, kotlin: true))
        #expect(included(0x1041, kotlin: false))
        #expect(!included(0x0001, kotlin: false, name: "<clinit>"))

        let kotlinSynthetic = decision(0x1001, kotlin: true, metro: false, owner: "example/Owner", name: "method", descriptor: "()V")
        #expect(kotlinSynthetic & (1 << 8) != 0)
        let bridge = decision(0x1041, kotlin: true, metro: false, owner: "example/Owner", name: "method", descriptor: "()V")
        #expect(bridge & (1 << 8) == 0)
    }

    @Test
    func helperAndConstructorClassificationMatrix() {
        let defaultMethod = decision(0x1009, kotlin: true, metro: false, owner: "example/Owner", name: "method$default", descriptor: "()V")
        #expect(defaultMethod & 1 != 0)
        #expect(defaultMethod & (1 << 8) == 0)

        let constructor = decision(0x1001, kotlin: true, metro: false, owner: "example/Owner", name: "<init>", descriptor: "(Lkotlin/jvm/internal/DefaultConstructorMarker;)V")
        #expect(constructor & 2 != 0)

        let adapter = decision(0x1009, kotlin: true, metro: false, owner: "example/Owner", name: "box-impl", descriptor: "()V")
        #expect(adapter & 4 != 0)

        let context = decision(0x1009, kotlin: true, metro: false, owner: "androidx/core/content/ContextKt", name: "getSystemService", descriptor: "(Landroid/content/Context;)Ljava/lang/Object;")
        #expect(context & (1 << 5) != 0)
        let activity = decision(0x1009, kotlin: true, metro: false, owner: "androidx/activity/ActivityViewModelLazyKt", name: "viewModels", descriptor: "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;")
        #expect(activity & (1 << 6) != 0)
        let hilt = decision(0x1009, kotlin: true, metro: false, owner: "androidx/hilt/navigation/compose/HiltViewModelKt", name: "hiltViewModel", descriptor: "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;")
        #expect(hilt & (1 << 7) != 0)
    }

    @Test
    func metroAccessorSelectionMatrix() {
        let access = decision(0x1009, kotlin: false, metro: true, owner: "example/Owner", name: "access$get", descriptor: "()V")
        #expect(access & (1 << 9) != 0)
        #expect(access & (1 << 13) != 0)

        let constructor = decision(0x0002, kotlin: false, metro: true, owner: "example/Owner", name: "<init>", descriptor: "()V")
        #expect(constructor & (1 << 9) != 0)
        #expect(constructor & (1 << 13) != 0)

        let privateMethod = decision(0x0002, kotlin: false, metro: true, owner: "example/Owner", name: "provide", descriptor: "()V")
        #expect(privateMethod & (1 << 9) == 0)
        #expect(privateMethod & (1 << 10) != 0)
        #expect(privateMethod & (1 << 13) == 0)
        #expect(privateMethod & (1 << 14) != 0)
    }

    private func decision(_ access: Int, kotlin: Bool, metro: Bool, owner: String, name: String, descriptor: String) -> Int {
        guard let bits = LeanParser.jvmClassfileAccessDecision(
            access: access,
            hasKotlinMetadata: kotlin,
            hasMetroAnnotation: metro,
            owner: owner,
            name: name,
            descriptor: descriptor
        ) else {
            Issue.record("Lean JVM classfile access planner is unavailable")
            return 0
        }
        return bits
    }
}
#endif
