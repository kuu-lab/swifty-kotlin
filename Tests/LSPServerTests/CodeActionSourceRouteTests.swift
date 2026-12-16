#if canImport(Testing)
import CompilerCore
import Testing

@Suite("LSP.CodeActionSourceRoute")
struct CodeActionSourceRouteTests {
    @Test
    func explicitEditsTakePrecedenceAndImplicitCodesAreExact() {
        #expect(LeanLSPCodeActionSourceRoute.select(
            code: "KSWIFTK-SEMA-OVERRIDE", hasExplicitEdits: true
        ) == .explicitEdits)
        #expect(LeanLSPCodeActionSourceRoute.select(
            code: "KSWIFTK-SEMA-OVERRIDE", hasExplicitEdits: false
        ) == .insertOverride)
        #expect(LeanLSPCodeActionSourceRoute.select(
            code: "\u{212A}SWIFTK-SEMA-0080", hasExplicitEdits: false
        ) == .removeConst)
        #expect(LeanLSPCodeActionSourceRoute.select(
            code: "KSWIFTK-SEMA-00800", hasExplicitEdits: false
        ) == .none)
    }
}
#endif
