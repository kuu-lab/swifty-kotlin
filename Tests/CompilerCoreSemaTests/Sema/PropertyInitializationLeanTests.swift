import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

struct PropertyInitializationLeanTests {
    @Test func reportsInitializationAndExtensionDiagnosticsInSourceOrder() throws {
        let source = """
        internal var stored: Int
        internal var Int.computed: Int
            get() = 1
        """
        let ctx = try semaContext(
            from: source,
            expecting: [
                .error("KSWIFTK-SEMA-0424", containing: "property must be initialized."),
                .error("KSWIFTK-SEMA-0425", containing: "extension property must have accessors or be abstract."),
            ],
            includeStdlib: false
        )

        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0424", "KSWIFTK-SEMA-0425"])
        let keywordRange = try #require(diagnostics.first?.primaryRange)
        let declarationRange = try #require(diagnostics.last?.primaryRange)
        let bytes = Array(source.utf8)
        #expect(String(decoding: bytes[keywordRange.start.offset..<keywordRange.end.offset], as: UTF8.self) == "var")
        #expect(declarationRange.start.offset == "internal var stored: Int\n".utf8.count)
        #expect(declarationRange.end.offset == source.utf8.count)
    }

    @Test(arguments: [true, false])
    func onlyScansAfterExemptionsHaveBeenChecked(hasInitializer: Bool) {
        var scans = 0
        func scan() -> Bool {
            scans += 1
            return true
        }

        let diagnostic = LeanParser.propertyInitializationDiagnostic(
            PropertyInitializationInput(
                modifiers: 0,
                owner: .file,
                ownerIsExpect: false,
                allowsImperativeInit: false,
                defersInitialization: false,
                hasInitializer: hasInitializer,
                hasDelegate: false,
                hasExplicitBackingField: false,
                isExtension: false,
                isVar: false,
                getter: .withBody,
                setter: .absent
            ),
            usesBackingField: scan()
        )
        #expect(scans == (hasInitializer ? 0 : 1))
        #expect(diagnostic == (hasInitializer ? .none : .mustInitialize))
    }
}
