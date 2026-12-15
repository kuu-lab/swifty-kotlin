@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibPropertyLinkLeanTests {
    @Test
    func leanPropertyLinkPlansMatchEveryFlagCombination() {
        let ownerKinds: [KlibPropertyOwnerKind] = [.unknown, .package, .member]
        for ownerKind in ownerKinds {
            for hasOwner in [false, true] {
                for hasBackingField in [false, true] {
                    for hasGetter in [false, true] {
                        for hasSetter in [false, true] {
                            for isExtension in [false, true] {
                                let plan = LeanParser.klibPropertyLink(
                                    ownerKind: ownerKind,
                                    hasOwner: hasOwner,
                                    hasBackingField: hasBackingField,
                                    hasGetter: hasGetter,
                                    hasSetter: hasSetter,
                                    isExtension: isExtension
                                )
                                let needsAccessorMap = ownerKind != .member || isExtension
                                #expect(plan.linkBackingField == (hasBackingField ? 1 : 0))
                                #expect(plan.setBackingFieldOwner == (hasOwner && hasBackingField ? 1 : 0))
                                #expect(plan.registerGetter == (hasGetter ? 1 : 0))
                                #expect(plan.registerSetter == (hasSetter ? 1 : 0))
                                #expect(plan.mapGetter == (needsAccessorMap && hasGetter ? 1 : 0))
                                #expect(plan.mapSetter == (needsAccessorMap && hasSetter ? 1 : 0))
                            }
                        }
                    }
                }
            }
        }
    }

    @Test
    func importsAndLowersKlibPropertiesWithoutNativeLink() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/PropertyLink")
        let consumer = fixtures.appendingPathComponent("Consumer.kt").path
        let library = fixtures.appendingPathComponent("properties.klib").path
        try #require(FileManager.default.fileExists(atPath: library))

        let ctx = makeCompilationContext(
            inputs: [consumer],
            moduleName: "KlibPropertyLink",
            emit: .kirDump,
            searchPaths: [library],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToLowering(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics.map(\.message))")
        let importDiagnostics = ctx.diagnostics.diagnostics.filter {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        }
        #expect(importDiagnostics.isEmpty, "\(importDiagnostics.map(\.message))")
        let kir = try #require(ctx.kir)
        #expect(!kir.arena.declarations.isEmpty)
    }
}
