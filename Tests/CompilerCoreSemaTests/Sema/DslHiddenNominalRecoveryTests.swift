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
    func nominalRecoveryRespectsActualDslMarker(includeMetaAnnotations: Bool, scenarioIndex: Int) throws {
        try verifyScenario(includeMetaAnnotations: includeMetaAnnotations, scenarioIndex: scenarioIndex)
    }

    @Test(arguments: [false, true], [7, 8, 10])
    func canonicalMarkerPrecedenceRespectsResolvedIdentity(includeMetaAnnotations: Bool, scenarioIndex: Int) throws {
        try verifyScenario(includeMetaAnnotations: includeMetaAnnotations, scenarioIndex: scenarioIndex)
    }

    private func verifyScenario(includeMetaAnnotations: Bool, scenarioIndex: Int) throws {
        let scenario = Self.scenarios[scenarioIndex]
        let path = "/virtual/dsl-hidden-nominal.kt"
        let files = ["kotlin/DslMarker.kt"] + (includeMetaAnnotations ? ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"] : [])
        let ctx = try makeCompilationContext(inputs: [path], bundledStdlibFiles: files)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(scenario.source.utf8))
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let sema = try #require(ctx.sema)
        let marker = try #require(sema.symbols.lookup(fqName: ["kotlin", "DslMarker"].map(ctx.interner.intern)))
        let markerInfo = try #require(sema.symbols.symbol(marker))
        #expect(markerInfo.kind == .annotationClass)
        #expect(!markerInfo.flags.contains(.synthetic))
        let markerFile = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.path(of: markerFile) == "__bundled_kotlin/DslMarker.kt")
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

@Suite
struct DslHiddenDefaultImportExtensionTests {
    private let consumerDeclarations = """
    package consumer
    @DslMarker annotation class Marker
    @Marker class Outer
    @Marker class Inner
    class Far
    """

    private func provider(_ declarations: String) -> String {
        """
        package kotlin.text
        import consumer.Outer
        import consumer.Inner
        import consumer.Far
        \(declarations)
        """
    }

    @Test(arguments: [false, true])
    func applicableHiddenDefaultExtensionDoesNotFallThrough(ambiguous: Bool) throws {
        let hidden = ambiguous ? """
        fun Outer.towerRoute(marker: Int, choice: String = ""): Int = 2
        fun Outer.towerRoute(marker: Int, choice: Long = 0L): Int = 3
        """ : "fun Outer.towerRoute(marker: Int): Int = 2"
        let ctx = try semaContext(from: [
            provider(hidden + "\nfun Far.towerRoute(marker: Int): Int = 7"),
            consumerDeclarations + """

            fun towerRoute(marker: Int, fallback: Int = 100): Int = fallback
            fun Far.probe(): Outer.() -> Inner.() -> Int = { { towerRoute(1) } }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-DSLMARKER")], bundledStdlibFiles: ["kotlin/DslMarker.kt"])
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "towerRoute", in: ast, interner: ctx.interner))
        let range = try #require(ast.arena.exprRange(call))
        #expect(sema.bindings.callBinding(for: call) == nil)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1)
        #expect(errors.first?.primaryRange == range)
    }

    enum Scenario: CaseIterable {
        case inapplicable, nearer, local, explicit
    }

    @Test(arguments: Scenario.allCases)
    func hiddenDefaultExtensionDoesNotDisplaceValidCalls(_ scenario: Scenario) throws {
        let extensions: String = switch scenario {
        case .inapplicable:
            "fun Outer.towerRoute(marker: String): Int = 2"
        case .nearer:
            """
            fun Outer.towerRoute(marker: Int): Int = 2
            fun Inner.towerRoute(marker: Int): Int = 3
            fun Far.towerRoute(marker: Int): Int = 7
            """
        case .local, .explicit:
            """
            fun Outer.towerRoute(marker: Int): Int = 2
            fun Far.towerRoute(marker: Int): Int = 7
            """
        }
        let body: String = switch scenario {
        case .inapplicable:
            "fun Far.probe(): Outer.() -> Inner.() -> Int = { { towerRoute(1) } }"
        case .nearer:
            "fun Far.probe(): Outer.() -> Inner.() -> Int = { { towerRoute(1) } }"
        case .local:
            """
            fun Far.probe(): Outer.() -> Inner.() -> Int = { {
                fun towerRoute(marker: Int): Int = 104
                towerRoute(1)
            } }
            """
        case .explicit:
            "fun Far.probe(): Outer.() -> Inner.() -> Int = outer@ { { this@outer.towerRoute(1) } }"
        }
        let fallback = scenario == .nearer ? "" : "fun towerRoute(marker: Int, fallback: Int = 100): Int = fallback"
        let ctx = try semaContext(from: [
            provider(extensions), consumerDeclarations + "\n" + fallback + "\n" + body,
        ], bundledStdlibFiles: ["kotlin/DslMarker.kt"])
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("towerRoute")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee), calleeName == name else { return nil }
            case let .memberCall(_, calleeName, _, _, _):
                guard calleeName == name else { return nil }
            default:
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        switch scenario {
        case .inapplicable:
            #expect(selected.fqName == ["consumer", "towerRoute"].map(ctx.interner.intern))
            #expect(signature.receiverType == nil)
        case .local:
            #expect(selected.flags.contains(.localFunction))
            #expect(signature.receiverType == nil)
        case .nearer, .explicit:
            #expect(selected.fqName == ["kotlin", "text", "towerRoute"].map(ctx.interner.intern))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominal) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the actual selected extension receiver")
                return
            }
            #expect(sema.symbols.symbol(nominal.classSymbol)?.fqName == ["consumer", scenario == .nearer ? "Inner" : "Outer"].map(ctx.interner.intern))
        }
    }
}
