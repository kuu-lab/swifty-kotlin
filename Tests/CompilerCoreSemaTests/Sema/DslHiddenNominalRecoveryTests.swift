@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DslHiddenNominalRecoveryTests {
    private struct Scenario {
        let name: String
        let source: String
        let expectedOwner: [String]?
    }

    private static let scenarios: [Scenario] = [
        Scenario(name: "HiddenNominal", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            class Other
            fun Other.route(): Int = 1
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: nil),
        Scenario(name: "HiddenDispatch", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun Inner.route(): Int = 2 }
            @Marker class Inner
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: nil),
        Scenario(name: "Explicit", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            class Other
            fun Other.route(): Int = 1
            fun Outer.probe(): Inner.() -> Int = { this@probe.route() }
            """, expectedOwner: ["Outer", "route"]),
        Scenario(name: "OtherMarker", source: """
            @DslMarker annotation class Marker
            @DslMarker annotation class Different
            @Marker class Outer { fun route(): Int = 2 }
            @Different class Inner
            class Other
            fun Other.route(): Int = 1
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: ["Outer", "route"]),
        Scenario(name: "Nearer", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner { fun route(): Int = 3 }
            class Other
            fun Other.route(): Int = 1
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: ["Inner", "route"]),
        Scenario(name: "TopLevel", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(value: String): Int = 2 }
            @Marker class Inner
            fun route(value: Int): Int = 4
            fun Outer.probe(): Inner.() -> Int = { route(1) }
            """, expectedOwner: ["route"]),
        Scenario(name: "Farther", source: """
            @DslMarker annotation class Marker
            class Far { fun route(value: Int): Int = 7 }
            @Marker class Outer { fun route(value: String): Int = 2 }
            @Marker class Inner
            class Other
            fun Other.route(value: Int): Int = 1
            fun Far.probe(): Outer.() -> Inner.() -> Int = { { route(1) } }
            """, expectedOwner: ["Far", "route"]),
        Scenario(name: "ApplicableHiddenTopLevel", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            fun route(): Int = 4
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: nil),
        Scenario(name: "ApplicableHiddenFarther", source: """
            @DslMarker annotation class Marker
            class Far { fun route(): Int = 7 }
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            class Other
            fun Other.route(): Int = 1
            fun Far.probe(): Outer.() -> Inner.() -> Int = { { route() } }
            """, expectedOwner: nil),
        Scenario(name: "LocalFunction", source: """
            @DslMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            fun Outer.probe(): Inner.() -> Int = {
                fun route(): Int = 5
                route()
            }
            """, expectedOwner: ["<local>", "route"]),
        Scenario(name: "CanonicalAlias", source: """
            import kotlin.DslMarker as RealMarker
            @RealMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            fun route(): Int = 4
            fun Outer.probe(): Inner.() -> Int = { route() }
            """, expectedOwner: nil),
    ]

    @Test(arguments: [false, true], [0, 1, 2, 3, 4, 5, 6, 9])
    func nominalRecoveryRespectsActualDslMarker(bundled: Bool, scenarioIndex: Int) throws {
        try verifyScenario(bundled: bundled, scenarioIndex: scenarioIndex)
    }

    @Test(arguments: [false, true], [7, 8, 10])
    func canonicalMarkerPrecedenceRespectsResolvedIdentity(bundled: Bool, scenarioIndex: Int) throws {
        try verifyScenario(bundled: bundled, scenarioIndex: scenarioIndex)
    }

    private func verifyScenario(bundled: Bool, scenarioIndex: Int) throws {
        let scenario = Self.scenarios[scenarioIndex]
        let path = "/virtual/dsl-hidden-nominal.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled {
            let file = try #require(BundledStdlib.collectBundledStdlibSources().first {
                $0.path.hasSuffix("/DslMarker.kt")
            })
            _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(scenario.source.utf8))
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let sema = try #require(ctx.sema)
        let marker = try #require(sema.symbols.lookup(fqName: ["kotlin", "DslMarker"].map(ctx.interner.intern)))
        let markerInfo = try #require(sema.symbols.symbol(marker))
        #expect(markerInfo.kind == .annotationClass)
        #expect(markerInfo.flags.contains(.synthetic) == !bundled)
        let userMarker = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Marker")]))
        #expect(sema.symbols.annotations(for: userMarker).contains {
            $0.annotationFQName == KnownCompilerAnnotation.dslMarker.qualifiedName
        })
        let calls = sema.bindings.callBindings.values.compactMap { binding -> [String]? in
            guard let callee = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(callee.name) == "route" else { return nil }
            return callee.flags.contains(.localFunction)
                ? ["<local>", "route"] : callee.fqName.map(ctx.interner.resolve)
        }
        let trace = "\(scenario.name): calls=\(calls), errors=\(diagnostics.map(\.code))"
        if let expected = scenario.expectedOwner {
            #expect(diagnostics.isEmpty, "\(trace)")
            #expect(calls.count == 1 && calls.first == expected, "\(trace)")
        } else {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-DSLMARKER" }, "\(trace)")
            #expect(calls.isEmpty, "\(trace)")
        }
    }
}
