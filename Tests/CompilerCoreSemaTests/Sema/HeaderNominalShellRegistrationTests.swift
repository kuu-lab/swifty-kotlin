#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct HeaderNominalShellRegistrationTests {
    @Test
    func syntheticShellReuseAndVisibility() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let interner = StringInterner()
        let pkg = [interner.intern("shellProbe")]

        let interface = phase.ensureInterfaceSymbol(
            named: "Interface", in: pkg, symbols: symbols, interner: interner, visibility: .internal
        )
        let enumeration = phase.ensureEnumClassSymbol(
            named: "Enum", in: pkg, symbols: symbols, interner: interner
        )
        let annotation = phase.ensureAnnotationClassSymbol(
            named: "Annotation", in: pkg, symbols: symbols, interner: interner
        )
        let entries: [(SymbolID, String, SymbolKind, Visibility)] = [
            (interface, "Interface", .interface, .internal),
            (enumeration, "Enum", .enumClass, .public),
            (annotation, "Annotation", .annotationClass, .public),
        ]
        for (id, spelling, kind, visibility) in entries {
            let symbol = try #require(symbols.symbol(id))
            #expect(symbol.kind == kind)
            #expect(symbol.visibility == visibility)
            #expect(symbol.fqName == pkg + [interner.intern(spelling)])
            #expect(symbol.flags == [.synthetic])
            #expect(symbol.declSite == nil)
            #expect(symbols.parentSymbol(for: id) == nil)
        }
        #expect(phase.ensureInterfaceSymbol(
            named: "Interface", in: pkg, symbols: symbols, interner: interner
        ) == interface)
        #expect(phase.ensureEnumClassSymbol(
            named: "Enum", in: pkg, symbols: symbols, interner: interner
        ) == enumeration)
        #expect(phase.ensureAnnotationClassSymbol(
            named: "Annotation", in: pkg, symbols: symbols, interner: interner
        ) == annotation)
        #expect(symbols.symbol(interface)?.visibility == .internal)

        // These three helpers deliberately reuse any existing FQName match.
        // The class helper has a separate kind-filtered lookup policy.
        let collision = interner.intern("Collision")
        let existing = symbols.define(
            kind: .property, name: collision, fqName: pkg + [collision],
            declSite: nil, visibility: .private
        )
        #expect(phase.ensureInterfaceSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(phase.ensureEnumClassSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(phase.ensureAnnotationClassSymbol(
            named: "Collision", in: pkg, symbols: symbols, interner: interner
        ) == existing)
        #expect(symbols.symbol(existing)?.visibility == .private)
        #expect(symbols.symbol(existing)?.kind == .property)
        #expect(symbols.lookupAll(fqName: pkg + [collision]) == [existing])
    }
}
#endif
