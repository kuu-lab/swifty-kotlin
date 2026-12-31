@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct OptInAnnotationLookupContractTests {
    @Test func qualifiedAliasWildcardAndWrongShortNameChooseDistinctMarkers() throws {
        let api = """
        package api
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "API marker")
        annotation class Gate
        @Gate fun unstable(): Int = 1
        """
        let other = """
        package other
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "Other marker")
        annotation class Gate
        """
        let consumer = """
        package client
        import api.Gate as Alias
        import api.unstable
        import other.Gate
        @OptIn(Alias::class) fun aliasAccepted(): Int = unstable()
        @OptIn(api.Gate::class) fun qualifiedAccepted(): Int = unstable()
        @OptIn(Gate::class) fun wrongMarker(): Int = unstable()
        """
        let wildcard = """
        package wildcard
        import api.*
        @OptIn(Gate::class) fun wildcardAccepted(): Int = unstable()
        """
        let ctx = try semaContext(
            from: [api, other, consumer, wildcard],
            expecting: [.error("KSWIFTK-SEMA-OPT-IN", count: 1)],
            includeStdlib: false
        )
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        let diagnostic = try #require(errors.first)
        #expect(diagnostic.message.contains("API marker"))
        #expect(!diagnostic.message.contains("Other marker"))
        let range = try #require(diagnostic.primaryRange)
        let wrongLine = try #require(consumer.range(of: "fun wrongMarker(): Int = unstable()"))
        let callStart = try #require(consumer[wrongLine].range(of: "unstable()")).lowerBound
        #expect(range.start.offset == consumer[..<callStart].utf8.count)
        let sema = try #require(ctx.sema)
        let unstable = try #require(ctx.symbol("api.unstable"))
        let ast = try #require(ctx.ast)
        var acceptedCalls = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "unstable" else { continue }
            let id = ExprID(rawValue: Int32(index))
            let callRange = try #require(ast.arena.exprRange(id))
            if callRange.start == range.start { continue }
            acceptedCalls += 1
            #expect(sema.bindings.callBinding(for: id)?.chosenCallee == unstable)
        }
        #expect(acceptedCalls == 3)
    }

    @Test func aliasedImportDoesNotExposeTheOriginalMarkerName() throws {
        let api = """
        package api
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "API marker")
        annotation class Gate
        @Gate fun unstable(): Int = 1
        """
        let consumer = """
        package client
        import api.Gate as Alias
        import api.unstable
        @OptIn(Gate::class) fun wrongName(): Int = unstable()
        """
        let ctx = try semaContext(
            from: [api, consumer],
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN", severity: .error).count == 1, "\(ctx.errorDiagnostics)")
    }
}
