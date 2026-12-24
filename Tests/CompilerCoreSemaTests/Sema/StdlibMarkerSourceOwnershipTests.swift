@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StdlibMarkerSourceOwnershipTests {
    enum Marker: CaseIterable, Sendable {
        case obsoleteWorkers
        case experimentalTime

        var packagePath: String {
            switch self {
            case .obsoleteWorkers: "native.concurrent"
            case .experimentalTime: "time"
            }
        }
        var name: String {
            switch self {
            case .obsoleteWorkers: "ObsoleteWorkersApi"
            case .experimentalTime: "ExperimentalTime"
            }
        }
        var path: String { "__bundled_kotlin/\(packagePath.replacingOccurrences(of: ".", with: "/"))/\(name).kt" }
        var expectedLevel: String {
            switch self {
            case .obsoleteWorkers: "WARNING"
            case .experimentalTime: "ERROR"
            }
        }
    }

    @Test(arguments: Marker.allCases, [false, true])
    func realMarkerOwnsMetadataWhenPresentButBareBootstrapRemains(marker: Marker, bundled: Bool) throws {
        let markerName = "kotlin.\(marker.packagePath).\(marker.name)"
        let ctx = makeContextFromSource("""
        import \(markerName)
        @\(marker.name)
        fun api() {}
        @OptIn(\(marker.name)::class)
        fun caller() { api() }
        """)
        if bundled {
            let source = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path == marker.path })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = markerName.split(separator: ".").map { ctx.interner.intern(String($0)) }
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let symbol = try #require(markers.first)
        #expect(sema.symbols.symbol(symbol)?.kind == .annotationClass)
        #expect(sema.symbols.isSyntheticStubSymbol(symbol) == !bundled)
        let optIn = sema.symbols.annotations(for: symbol).filter { $0.annotationFQName == "kotlin.RequiresOptIn" }
        #expect(optIn.count == 1)
        let record = try #require(optIn.first)
        #expect(record.arguments.contains { $0.replacingOccurrences(of: " ", with: "").contains("RequiresOptIn.Level.\(marker.expectedLevel)") })
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        if bundled {
            let initID = try #require(constructors.first)
            #expect(!sema.symbols.isSyntheticStubSymbol(initID))
        }
    }
}
