@testable import CompilerCore
import Testing

struct ImportedEnumEnsureInitResolutionTests {
    @Test func importedEnsureInitWinsOverLegacyCompanionInitializer() {
        let enumEnsureInit = SymbolID(rawValue: 11)
        let companionLazyInit = SymbolID(rawValue: 23)

        #expect(LeanParser.importedEnumEnsureInitChoice(
            enumEnsureInit: enumEnsureInit,
            companionLazyInit: companionLazyInit
        ) == .importedEnsureInit(enumEnsureInit))
    }

    @Test func missingEnsureInitFallsBackToLegacyCompanionInitializer() {
        let companionLazyInit = SymbolID(rawValue: 23)

        #expect(LeanParser.importedEnumEnsureInitChoice(
            enumEnsureInit: nil,
            companionLazyInit: companionLazyInit
        ) == .legacyCompanionInit(companionLazyInit))
    }

    @Test func missingInitializersKeepsTheExistingEmptyPath() {
        #expect(LeanParser.importedEnumEnsureInitChoice(
            enumEnsureInit: nil,
            companionLazyInit: nil
        ) == .some(ImportedEnumEnsureInitChoice.none))
    }
}
