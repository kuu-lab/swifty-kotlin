@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ReceiverTypeDslMarkerTests {
    private static let bundledFiles = ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt", "kotlin/DslMarker.kt"]
    private static let provider = """
        package adapters
        @DslMarker
        @Target(AnnotationTarget.TYPE)
        annotation class Marker
        @DslMarker
        @Target(AnnotationTarget.TYPE)
        annotation class Second
        class Outer {
            val label: String = "outer"
            fun route(x: String): String = x
        }
        fun route(x: Int): String = "outside"
        class Inner
        class Near { val label: String = "near" }
        fun <R> outer(x: Outer, block: @Marker Outer.() -> R): R = x.block()
        fun <R> inner(x: Inner, block: @Marker Inner.() -> R): R = x.block()
        fun <R> plainOuter(x: Outer, block: Outer.() -> R): R = x.block()
        fun <R> plainInner(x: Inner, block: Inner.() -> R): R = x.block()
        fun <R> distinct(x: Inner, block: @Second Inner.() -> R): R = x.block()
        fun <R> nearest(x: Near, block: @Marker Near.() -> R): R = x.block()
        typealias Alias = Marker
        fun <R> aliased(x: Inner, block: @Alias Inner.() -> R): R = x.block()
        fun <R> multi(x: Inner, block: @Marker @Second Inner.() -> R): R = x.block()
        fun <R> first(block: @Marker Inner.() -> R, x: Inner): R = x.block()
        @Target(AnnotationTarget.TYPE)
        annotation class NotDsl
        fun <R> unmarked(x: Inner, block: @NotDsl Inner.() -> R): R = x.block()
        fun fixedOuter(x: Outer, block: @Marker Outer.() -> String): String = x.block()
        fun fixedInner(x: Inner, block: @Marker Inner.() -> String): String = x.block()
        fun fixedPlain(x: Inner, block: Inner.() -> String): String = x.block()
        class Namespace {
            @DslMarker
            @Target(AnnotationTarget.TYPE)
            annotation class Marker
        }
        fun namespaced(x: Inner, block: @Namespace.Marker Inner.() -> String): String = x.block()
        """
    private static let imports = """
        package client
        import adapters.*
        """
    private static let allowed = """
        fun explicit(x: Outer, i: Inner): String = outer(x) { inner(i) { x.label } }
        fun direct(x: Outer): String = outer(x) { label }
        fun plainNear(x: Outer, i: Inner): String = outer(x) { plainInner(i) { label } }
        fun plainFar(x: Outer, i: Inner): String = plainOuter(x) { inner(i) { label } }
        fun plainBoth(x: Outer, i: Inner): String = plainOuter(x) { plainInner(i) { label } }
        fun other(x: Outer, i: Inner): String = outer(x) { distinct(i) { label } }
        fun nearer(x: Outer, n: Near): String = outer(x) { nearest(n) { label } }
        fun same(x: Outer, y: Outer): String = outer(x) { outer(y) { label } }
        fun plainDistinct(x: Outer, i: Inner): String = outer(x) { unmarked(i) { label } }
        fun fallback(x: Outer, i: Inner): String = outer(x) { inner(i) { route(2) } }
        fun nearestPlain(x: Outer, y: Outer, i: Inner): String = outer(x) { plainOuter(y) { inner(i) { label } } }
        fun explicitOuter(x: Outer, i: Inner): String = outer(x) { inner(i) { this@outer.label } }
        fun fixed(x: Outer, i: Inner): String = fixedOuter(x) { fixedPlain(i) { label } }
        fun differentName(x: Outer, i: Inner): String = fixedOuter(x) { namespaced(i) { label } }
        """
    private static let hidden = """
        fun hidden(x: Outer, i: Inner): String = outer(x) { inner(i) { label } }
        fun named(x: Outer, i: Inner): String = outer(block = { inner(block = { label }, x = i) }, x = x)
        fun hiddenAlias(x: Outer, i: Inner): String = outer(x) { aliased(i) { label } }
        fun hiddenMulti(x: Outer, i: Inner): String = outer(x) { multi(i) { label } }
        fun hiddenFirst(x: Outer, i: Inner): String = outer(x) { first(x = i, block = { label }) }
        fun hiddenSame(x: Outer, i: Inner, j: Inner): String = outer(x) { inner(i) { plainInner(j) { label } } }
        fun fixedBlocked(x: Outer, i: Inner): String = fixedOuter(x) { fixedInner(i) { label } }
        """

    @Test
    func callbackMarkersBelongToTheSelectedReceiverOccurrence() throws {
        try checkClients { source, errors in
            try semaContext(from: [Self.provider, source], expecting: errors, bundledStdlibFiles: Self.bundledFiles)
        }
    }

    @Test
    func libraryPreservesTheMarkerAtTheOriginalParameterPosition() throws {
        try withTemporaryFile(contents: Self.provider) { path in
            let producer = try makeCompilationContext(inputs: [path],
                bundledStdlibFiles: Self.bundledFiles, moduleName: "ReceiverDslProvider", emit: .library)
            let library = URL(fileURLWithPath: producer.options.outputPath + ".kklib")
            defer { try? FileManager.default.removeItem(at: library) }
            try runToKIR(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.errorDiagnostics)")
            try LoweringPhase().run(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.errorDiagnostics)")
            let metadata = library.appendingPathComponent("metadata.bin")
            let records = MetadataDecoder().decode(try Data(contentsOf: metadata))
            let marked = try #require(records.first { $0.fqName == "adapters.fixedInner" })
            let plain = try #require(records.first { $0.fqName == "adapters.fixedPlain" })
            #expect(marked.typeSignature == plain.typeSignature)
            for (name, markers) in Self.expectedMarkers {
                let record = try #require(records.first { $0.fqName == name })
                #expect(record.parameterReceiverDslMarkers == markers, "\(name)")
                #expect(record.typeSignature?.contains("Marker") == false)
                #expect(!record.annotations.contains { $0.annotationFQName == "adapters.Marker" })
            }
            try checkClients { source, errors in
                try withTemporaryFile(contents: source) { input in
                    let ctx = try makeCompilationContext(
                        inputs: [input], bundledStdlibFiles: Self.bundledFiles, searchPaths: [library.path]
                    )
                    try runSema(ctx)
                    assertExpectedDiagnostics(errors, in: ctx)
                    return ctx
                }
            }
        }
    }

    private static let expectedMarkers: [String: [[String]]] = [
        "adapters.outer": [[], ["adapters.Marker"]],
        "adapters.inner": [[], ["adapters.Marker"]],
        "adapters.plainOuter": [],
        "adapters.plainInner": [],
        "adapters.distinct": [[], ["adapters.Second"]],
        "adapters.nearest": [[], ["adapters.Marker"]],
        "adapters.aliased": [[], ["adapters.Marker"]],
        "adapters.multi": [[], ["adapters.Marker", "adapters.Second"]],
        "adapters.first": [["adapters.Marker"], []],
        "adapters.unmarked": [],
        "adapters.fixedOuter": [[], ["adapters.Marker"]],
        "adapters.fixedInner": [[], ["adapters.Marker"]],
        "adapters.fixedPlain": [],
        "adapters.namespaced": [[], ["adapters.Namespace.Marker"]],
    ]

    private func checkClients(
        compile: (String, [ExpectedDiagnostic]) throws -> CompilationContext
    ) throws {
        let allowed = try compile(Self.imports + "\n" + Self.allowed, [])
        let sema = try #require(allowed.sema)
        for (name, markers) in Self.expectedMarkers {
            let symbol = try #require(allowed.symbol(name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let index = name == "adapters.first" ? 0 : 1
            guard case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[index]) else {
                Issue.record("Expected a receiver function type for \(name)")
                continue
            }
            #expect(callback.receiverDslMarkers == (markers.isEmpty ? nil : markers[index]), "\(name)")
            let receiver = try #require(callback.receiver)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal receiver for \(name)")
                continue
            }
            #expect(!sema.symbols.annotations(for: owner.classSymbol).contains {
                $0.annotationFQName == "adapters.Marker"
            })
        }
        let outer = try #require(allowed.symbol("adapters.Outer.label"))
        let near = try #require(allowed.symbol("adapters.Near.label"))
        let labels = try labelReferences(allowed)
        let selected = labels.compactMap { sema.bindings.identifierSymbol(for: $0) }
        #expect(labels.count == 11)
        #expect(selected.filter { $0 == outer }.count == 10)
        #expect(selected.filter { $0 == near }.count == 1)
        let route = try #require(allowed.symbol("adapters.route"))
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == route }.count == 1)

        let blocked = try compile(Self.imports + "\n" + Self.hidden, [
            .error("KSWIFTK-SEMA-DSLMARKER", containing: "'label'", count: 7),
        ])
        let rejected = try #require(blocked.sema)
        let hiddenLabels = try labelReferences(blocked)
        #expect(hiddenLabels.count == 7)
        for id in hiddenLabels {
            #expect(rejected.bindings.exprType(for: id) == rejected.types.errorType)
            #expect(rejected.bindings.identifierSymbol(for: id) == nil)
            #expect(rejected.bindings.implicitReceiverOuterReceiver(for: id) == nil)
        }
    }

    private func labelReferences(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        let label = ctx.interner.intern("label")
        return ast.arena.exprs.indices.compactMap { index in
            guard case let .nameRef(name, _) = ast.arena.exprs[index], name == label else { return nil }
            return ExprID(rawValue: Int32(index))
        }
    }
}
