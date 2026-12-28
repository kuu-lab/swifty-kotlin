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
