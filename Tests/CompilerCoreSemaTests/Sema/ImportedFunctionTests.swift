#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedInlineFunctionStoreTests {
    /// Import must not pay the artifact read + parse for every inline
    /// symbol up front: after `runToKIR` the store only holds descriptors,
    /// and the body is resolved the first time a caller asks for it.
    @Test func testImportRegistersDescriptorAndDefersParsing() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "LazyInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let metadata = """
        symbols=1
        function LazyBody fq=lib.foo schema=v1 arity=0 suspend=0 inline=1
        """
        let kirbin = """
        version=2
        params=0
        suspend=false
        body:
        beginBlock
        const result=3 value=null
        call calleeB64=cHJvYmU= args=[] result=2 canThrow=1 thrownResult=3
        call calleeB64=cHJvYmU= args=[] result=4 canThrow=1
        returnValue value=1
        """

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "LazyBody", fqName: "lib.foo", arity: 0, isInline: true)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try kirbin.write(to: inlineDir.appendingPathComponent("LazyBody.kirbin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "import lib.foo\nfun main() { foo() }") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "LazyInlineApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let store = sema.importedInlineFunctions
            let symbol = try #require(ctx.symbol("lib.foo"))
            #expect(store.pendingBodySymbols.contains(symbol))
            #expect(store.descriptors.isEmpty)
            #expect(store.functions.isEmpty)
            let kirModule = try #require(ctx.kir)
            sema.resolveDemandedImportedInlineBodies?(kirModule)
            // A demand scan installs one descriptor but must not parse the body.
            #expect(!store.isEmpty)
            #expect(store.descriptors.count == 1)
            #expect(store.descriptors[symbol] != nil)
            #expect(store.functions.isEmpty)
            let arena = KIRArena()
            let resolved = try #require(store.function(for: symbol, arena: arena))
            #expect(!resolved.body.isEmpty)
            let calls = resolved.body.compactMap { instruction -> KIRExprID?? in
                guard case let .call(_, _, _, _, _, thrownResult, _, _) = instruction else { return nil }
                return .some(thrownResult)
            }
            try #require(calls.count == 2)
            #expect(calls[0] != nil)
            #expect(calls[1] == nil)

            // Once resolved, the descriptor is consumed and the body is
            // cached — a second lookup reuses it without re-parsing.
            #expect(store.descriptors.isEmpty)
            #expect(store.functions[symbol]?.body.isEmpty == false)
            #expect(store.function(for: symbol, arena: arena) != nil)
            #expect(store.functions.count == 1)
        }
    }

    /// A descriptor whose artifact fails to parse drops out of the store,
    /// mirroring the eager path where a failed import left no table entry.
    @Test func testFailedParseRemovesDescriptor() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "BadInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let metadata = """
        symbols=1
        function BadBody fq=lib.foo schema=v1 arity=0 suspend=0 inline=1
        """
        let kirbin = """
        version=2
        params=0
        suspend=false
        body:
        beginBlock
        totallyUnknownOpcode result=1
        returnValue value=1
        """

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "BadBody", fqName: "lib.foo", arity: 0, isInline: true)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try kirbin.write(to: inlineDir.appendingPathComponent("BadBody.kirbin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "import lib.foo\nfun main() { foo() }") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "BadInlineApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let store = sema.importedInlineFunctions
            let symbol = try #require(ctx.symbol("lib.foo"))
            let kirModule = try #require(ctx.kir)
            sema.resolveDemandedImportedInlineBodies?(kirModule)
            try #require(store.descriptors[symbol] != nil)
            let arena = KIRArena()
            #expect(store.function(for: symbol, arena: arena) == nil)
            // Failure matches the eager import outcome: no descriptor, no
            // function, and the symbol is recorded as failed rather than
            // retried on every call site.
            #expect(store.descriptors.isEmpty)
            #expect(store.functions.isEmpty)
            #expect(store.failedSymbols.contains(symbol))
            #expect(store.function(for: symbol, arena: arena) == nil)
        }
    }

    /// Compact-index imports keep an inline body's descriptor deferred until
    /// the lowering-time demand scan. BuildKIR's function-value gate must
    /// still treat that pending body as available — otherwise a captured
    /// non-local-return lambda is boxed into a `kk_function_value_adapter_*`
    /// thunk that references the lambda's `isInlineOnly` (never emitted)
    /// implementation symbol, producing an undefined `kk_lambda_*` at link
    /// time (KUU-3157).
    @Test func testPendingInlineBodyKeepsRawLambdaArgument() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "PendingInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let records = [MetadataRecord(
            kind: .function,
            mangledName: "_kk_apply",
            fqName: "demo.apply",
            arity: 1,
            isInline: true,
            typeSignature: "F1<F1<I,I>,I>",
            valueParameterAllowsNonLocalReturn: [true],
            valueParameterNames: ["block"]
        )]
        let metadata = MetadataEncoder().serializeCompactIndexed(records)
        let kirbin = """
        version=2
        params=0
        suspend=false
        body:
        beginBlock
        returnValue value=1
        """

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"))
        try kirbin.write(
            to: inlineDir.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: "_kk_apply")),
            atomically: true, encoding: .utf8
        )

        let source = """
        fun box(marker: Int): Int {
            val result = demo.apply { if (marker > 0) return marker else it }
            return result
        }
        fun main() { box(3) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "PendingInlineApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: false
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let applySymbol = try #require(ctx.symbol("demo.apply"))
            #expect(sema.importedInlineFunctions.pendingBodySymbols.contains(applySymbol))

            let module = try #require(ctx.kir)
            let functions = module.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            let box = try findKIRFunction(named: "box", in: module, interner: ctx.interner)
            // The captured non-local return identifies the real inline-only body,
            // independently of generated symbol spelling.
            let lambdas = functions.filter { function in
                function.isInlineOnly && function.body.contains {
                    guard case let .nonLocalReturn(_, target) = $0 else { return false }
                    return target == .function(box.symbol)
                }
            }
            try #require(lambdas.count == 1)
            let lambda = try #require(lambdas.first)
            #expect(!(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol] ?? []).isEmpty)
            let applyCallArguments = box.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == applySymbol
                else { return nil }
                return arguments
            }
            try #require(applyCallArguments.count == 1)
            #expect(applyCallArguments[0].contains {
                module.arena.expr($0) == .symbolRef(lambda.symbol)
            })
            // An adapter would call the inline-only symbol at runtime, even
            // if its wrapped value were not used by the selected apply call.
            #expect(!functions.flatMap(\.body).contains { instruction in
                switch instruction {
                case let .call(symbol, _, _, _, _, _, _, _),
                     let .virtualCall(symbol, _, _, _, _, _, _, _):
                    return symbol == lambda.symbol
                default:
                    return false
                }
            })
        }
    }

    /// When demanded inline bodies are resolved from indexed metadata, the store
    /// must register a descriptor without pre-populating `functions[symbol]`,
    /// ensuring Materializer still rewrites lambdas and non-local returns.
    @Test func testDemandResolutionRegistersDescriptorWithoutPrepopulatingFunction() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "DemandLazyInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let metadata = """
        symbols=1
        function LazyBody fq=lib.foo schema=v1 arity=0 suspend=0 inline=1
        """
        let kirbin = """
        version=2
        params=0
        suspend=false
        body:
        beginBlock
        returnValue value=1
        """

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "LazyBody", fqName: "lib.foo", arity: 0, isInline: true)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try kirbin.write(to: inlineDir.appendingPathComponent("LazyBody.kirbin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "import lib.foo\nfun main() { foo() }") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "DemandLazyInlineApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let store = sema.importedInlineFunctions
            let symbol = try #require(ctx.symbol("lib.foo"))
            #expect(store.pendingBodySymbols.contains(symbol))
            #expect(store.descriptors[symbol] == nil)
            let kirModule = try #require(ctx.kir)
            sema.resolveDemandedImportedInlineBodies?(kirModule)

            #expect(store.descriptors[symbol] != nil)
            #expect(store.functions[symbol] == nil)
        }
    }
}

@Suite
struct ImportedImplicitReceiverExtensionTests {
    @Test
    func issueMinimalReproducerWithUnitBuilder() throws {
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            class Source
            fun Sink.writePacket(p: Source) {}
            fun buildP(b: Sink.() -> Unit) {}
            """,
            """
            package app
            import lib.*
            class BWC
            fun BWC.writePacket(p: Source) {}
            fun main() { buildP { writePacket(Source()) } }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        try expectImportedInnerReceiverCall(in: ctx)
    }

    @Test(arguments: ["import lib.*", "import lib.Sink\nimport lib.Source\nimport lib.buildP\nimport lib.writePacket"])
    func incompatiblePackageExtensionDoesNotHideImportedExtension(imports: String) throws {
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            class Source
            fun Sink.writePacket(p: Source): Int = 7
            fun buildP(b: Sink.() -> Int): Int = Sink().b()
            """,
            """
            package app
            \(imports)
            class BWC
            fun BWC.writePacket(p: Source): Int = 9
            fun use(): Int = buildP { writePacket(Source()) }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        try expectImportedInnerReceiverCall(in: ctx)
    }

    @Test(arguments: [true, false])
    func applicablePackageExtensionKeepsPrecedence(importExtension: Bool) throws {
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            class Source
            fun Sink.writePacket(p: Source): Int = 7
            fun buildP(b: Sink.() -> Int): Int = Sink().b()
            """,
            """
            package app
            \(importExtension ? "import lib.*" : "import lib.Sink\nimport lib.Source\nimport lib.buildP")
            fun Sink.writePacket(p: Source): Int = 9
            fun use(): Int = buildP { writePacket(Source()) }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let local = try #require(ctx.symbol("app.writePacket"))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == local })
    }

    @Test(arguments: ["writePacket(Source())", "this.writePacket(Source())"])
    func unimportedExtensionRemainsUnavailable(call: String) throws {
        let expectedDiagnostic = call.hasPrefix("this.") ? "KSWIFTK-SEMA-0024" : "KSWIFTK-SEMA-0002"
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            class Source
            fun Sink.writePacket(p: Source): Int = 7
            fun buildP(b: Sink.() -> Int): Int = Sink().b()
            """,
            """
            package app
            import lib.Sink
            import lib.Source
            import lib.buildP
            class BWC
            fun BWC.writePacket(p: Source): Int = 9
            fun use(): Int = buildP { \(call) }
            """,
        ], expecting: [.error(expectedDiagnostic)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == expectedDiagnostic }, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let imported = try #require(ctx.symbol("lib.writePacket"))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == imported })
    }

    @Test
    func importedInnerReceiverExtensionWinsOverPackageOuterReceiver() throws {
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            class Source
            fun Sink.writePacket(p: Source): Int = 7
            fun buildP(b: Sink.() -> Int): Int = Sink().b()
            """,
            """
            package app
            import lib.*
            class BWC
            fun BWC.writePacket(p: Source): Int = 9
            fun BWC.use(): Int = buildP { writePacket(Source()) }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        try expectImportedInnerReceiverCall(in: ctx)
    }

    @Test
    func importedExtensionContextualizesLambdaBeforeArgumentInference() throws {
        let ctx = try semaContext(from: [
            """
            package lib
            class Sink
            fun Sink.writePacket(b: (Int) -> Int): Int = b(7)
            fun buildP(b: Sink.() -> Int): Int = Sink().b()
            """,
            """
            package app
            import lib.*
            class BWC
            fun BWC.writePacket(b: (String) -> Int): Int = b("wrong")
            fun use(): Int = buildP { writePacket { it + 1 } }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        try expectImportedInnerReceiverCall(in: ctx)
    }

    private func expectImportedInnerReceiverCall(in ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let imported = try #require(ctx.symbol("lib.writePacket"))
        let call = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == imported }?.key)
        #expect(sema.bindings.implicitReceiverMemberNames[call] == ctx.interner.intern("writePacket"))
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == nil)
    }
}
#endif
