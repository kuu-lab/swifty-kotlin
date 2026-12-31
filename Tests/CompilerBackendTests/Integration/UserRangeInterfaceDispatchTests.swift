@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct UserRangeInterfaceDispatchTests {
    private static let declarations = """
        package kotlin.ranges
        interface OpenEndRange<T> {
            fun isEmpty(): Boolean
            operator fun contains(value: T): Boolean
        }
        class Own : OpenEndRange<Int> {
            override fun isEmpty(): Boolean = true
            override fun contains(value: Int): Boolean = value == 7
        }
        class OwnDouble : OpenEndRange<Double> {
            override fun isEmpty(): Boolean = true
            override fun contains(value: Double): Boolean = value == 7.0
        }
        class OwnFloat : OpenEndRange<Float> {
            override fun isEmpty(): Boolean = true
            override fun contains(value: Float): Boolean = value == 7.0f
        }
        interface Box<T> { operator fun contains(value: T): Boolean }
        """

    private static let calls = """
        fun direct(r: OpenEndRange<Int>): Boolean = r.isEmpty()
        fun directContains(r: OpenEndRange<Int>): Boolean = r.contains(7)
        fun safe(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
        fun safeContains(r: OpenEndRange<Int>?): Boolean? = r?.contains(7)
        fun directConcrete(r: Own): Boolean = r.isEmpty()
        fun containsConcrete(r: Own): Boolean = r.contains(7)
        fun directDouble(r: OpenEndRange<Double>): Boolean = r.isEmpty()
        fun directDoubleContains(r: OpenEndRange<Double>): Boolean = r.contains(7.0)
        fun safeDouble(r: OpenEndRange<Double>?): Boolean? = r?.isEmpty()
        fun safeDoubleContains(r: OpenEndRange<Double>?): Boolean? = r?.contains(7.0)
        fun directFloat(r: OpenEndRange<Float>): Boolean = r.isEmpty()
        fun directFloatContains(r: OpenEndRange<Float>): Boolean = r.contains(7.0f)
        fun safeFloat(r: OpenEndRange<Float>?): Boolean? = r?.isEmpty()
        fun safeFloatContains(r: OpenEndRange<Float>?): Boolean? = r?.contains(7.0f)
        fun boxControl(r: Box<Int>): Boolean = r.contains(7)
        """

    @Test
    func actualUserRangeInterfaceMembersKeepOrdinaryItableDispatch() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + Self.calls,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try checkDispatch(ctx, imported: false)
    }

    @Test
    func projectArtifactImportsKeepActualUserRangeInterfaceDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeInterfaceProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeInterfaceProject", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.OpenEndRange
            import kotlin.ranges.Own
            import kotlin.ranges.Box
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(
                inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkDispatch(ctx, imported: true)
        }
    }

    @Test
    func actualBundledFloatingRangeMembersRetainTheirCarrierABI() throws {
        let ctx = try kirContext(from: """
            fun directDouble(r: OpenEndRange<Double>): Boolean = r.isEmpty()
            fun directDoubleContains(r: OpenEndRange<Double>): Boolean = r.contains(7.0)
            fun directFloat(r: OpenEndRange<Float>): Boolean = r.isEmpty()
            fun directFloatContains(r: OpenEndRange<Float>): Boolean = r.contains(7.0f)
            """, bundledStdlibFiles: [
                "kotlin/ranges/OpenEndRange/OpenEndRange.kt",
                "kotlin/Comparable.kt",
                "kotlin/internal/Annotations.kt",
            ])
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let prefix = ["kotlin", "ranges", "OpenEndRange"].map(interner.intern)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, member, link, arity) in [
            ("directDouble", "isEmpty", "__kk_double_range_isEmpty", 1),
            ("directFloat", "isEmpty", "__kk_float_range_isEmpty", 1),
            ("directDoubleContains", "contains", "__kk_double_range_contains", 2),
            ("directFloatContains", "contains", "__kk_float_range_contains", 2),
        ] {
            let selected = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(member)]))
            let file = try #require(sema.symbols.sourceFileID(for: selected))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.filter {
                guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && interner.resolve(callee) == link && arguments.count == arity && !canThrow
            }
            #expect(calls.count == 1, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
    }

    @Test(arguments: [false, true])
    func inferredFloatingRangesKeepRealInterfaceOwnershipAcrossUserLibrary(imported: Bool) throws {
        let bundledFiles = [
            "kotlin/Comparable.kt",
            "kotlin/internal/Annotations.kt",
            "kotlin/ranges/ClosedRange/ClosedRange.kt",
            "kotlin/ranges/ClosedFloatingPointRange/ClosedFloatingPointRange.kt",
            "kotlin/ranges/OpenEndRange/OpenEndRange.kt",
        ]
        let producerPath = "/virtual/floating-provider.kt"
        let consumerPath = "/virtual/floating-consumer.kt"
        let provider = """
            package floatingprovider
            fun floatClosed() = 1.0f..3.0f
            fun floatOpen() = 1.0f..<3.0f
            fun doubleClosed() = 1.0..3.0
            fun doubleOpen() = 1.0..<3.0
            fun <T> identity(v: T): T = v
            fun genericFloat() = identity(1.0f..3.0f)
            fun genericDouble() = identity(1.0..<3.0)
            """
        let positive = """
            package floatingconsumer
            import floatingprovider.*
            fun closedFloat(): ClosedFloatingPointRange<Float> = floatClosed()
            fun openFloat(): OpenEndRange<Float> = floatOpen()
            fun closedDouble(): ClosedFloatingPointRange<Double> = doubleClosed()
            fun openDouble(): OpenEndRange<Double> = doubleOpen()
            fun genericClosed(): ClosedFloatingPointRange<Float> = genericFloat()
            fun genericOpen(): OpenEndRange<Double> = genericDouble()
            fun Float.scalarOnly(): String = "float"
            fun Double.scalarOnly(): String = "double"
            fun trueFloat(): String = 2.0f.scalarOnly()
            fun trueDouble(): String = 2.0.scalarOnly()
            fun probeClosed(): Boolean = 2.0f in floatClosed()
            fun probeOpen(): Boolean = 2.0 in doubleOpen()
            fun safeOpen(r: OpenEndRange<Double>?): Boolean? = r?.contains(2.0)
            fun safeClosed(r: ClosedFloatingPointRange<Float>?): Boolean? = r?.isEmpty()
            fun genericAny(r: Any): Any = r
            fun genericControl(): Any = genericAny(floatClosed())
            fun selectedLexical(): String {
                operator fun Float.rangeTo(other: Float): String = "local"
                return 1.0f..3.0f
            }
            """
        let negative = """
            package floatingconsumer
            import floatingprovider.*
            fun Float.scalarOnly(): String = "float"
            fun Double.scalarOnly(): String = "double"
            fun directFloat(): String = (1.0f..3.0f).scalarOnly()
            fun directDouble(): String = (1.0..<3.0).scalarOnly()
            fun importedFloat(): String = floatClosed().scalarOnly()
            fun importedDouble(): String = doubleOpen().scalarOnly()
            fun importedGenericFloat(): String = genericFloat().scalarOnly()
            fun importedGenericDouble(): String = genericDouble().scalarOnly()
            """

        let producer = try makeCompilationContext(inputs: [producerPath],
            bundledStdlibFiles: bundledFiles, moduleName: "FloatingProvider", emit: .library)
        let library = URL(fileURLWithPath: producer.options.outputPath + ".kklib")
        defer { try? FileManager.default.removeItem(at: library) }
        _ = producer.sourceManager.addFile(path: producerPath, contents: Data(provider.utf8))
        try runToKIR(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try checkFloatingProducerSignatures(producer, imported: false)
        try checkFloatingFactoryCalls(producer)
        try LoweringPhase().run(producer)
        try checkFloatingFactoryCalls(producer)
        if imported {
            // The five bundled interface files are intentionally not exported
            // by this ordinary user library; re-inject their canonical source
            // in the consumer below and inspect the actual imported signatures.
            try CodegenPhase().run(producer)
            for relative in ["manifest.json", "metadata.bin", "objects/FloatingProvider_0.o"] {
                #expect(FileManager.default.fileExists(atPath: library.appendingPathComponent(relative).path))
            }
        }

        func consumer(_ source: String) throws -> CompilationContext {
            let ctx = try makeCompilationContext(
                inputs: imported ? [consumerPath] : [producerPath, consumerPath],
                bundledStdlibFiles: bundledFiles,
                searchPaths: imported ? [library.path] : []
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: producerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        let client = try consumer(positive)
        try runToKIR(client)
        try #require(!client.diagnostics.hasError, "\(client.diagnostics.diagnostics)")
        try checkFloatingProducerSignatures(client, imported: imported)
        try checkFloatingConsumerCalls(client)
        try LoweringPhase().run(client)
        try checkFloatingConsumerCalls(client)

        // Float/Double scalar overloads and the former Int carrier overload
        // are independent negative controls. Never accept an erased marker
        // as a scalar receiver after passing through a user artifact.
        for markerOnly in [false, true] {
            let source = markerOnly
                ? negative.replacingOccurrences(of: "fun Float.scalarOnly()", with: "fun Int.scalarOnly()")
                    .replacingOccurrences(of: "fun Double.scalarOnly(): String = \"double\"\n", with: "")
                : negative
            let invalid = try consumer(source)
            try runSema(invalid)
            let sema = try #require(invalid.sema)
            let ast = try #require(invalid.ast)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .memberCall(_, name, _, _, _) = expr,
                      invalid.interner.resolve(name) == "scalarOnly" else { return nil }
                return ExprID(rawValue: Int32(index))
            }
            #expect(calls.count == 6)
            #expect(invalid.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: 6))
            for call in calls {
                #expect(sema.bindings.callBinding(for: call) == nil)
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
            }
        }
    }

    private func checkFloatingProducerSignatures(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        for (name, owner, element) in [
            ("floatClosed", "ClosedFloatingPointRange", sema.types.floatType),
            ("floatOpen", "OpenEndRange", sema.types.floatType),
            ("doubleClosed", "ClosedFloatingPointRange", sema.types.doubleType),
            ("doubleOpen", "OpenEndRange", sema.types.doubleType),
            ("genericFloat", "ClosedFloatingPointRange", sema.types.floatType),
            ("genericDouble", "OpenEndRange", sema.types.doubleType),
        ] {
            let declaration = try #require(sema.symbols.lookup(fqName: ["floatingprovider", name].map(interner.intern)))
            let symbol = try #require(sema.symbols.symbol(declaration))
            #expect(symbol.flags.contains(.importedLibrary) == imported)
            let range = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "ranges", owner].map(interner.intern)))
            let source = try #require(sema.symbols.sourceFileID(for: range))
            #expect(ctx.sourceManager.origin(of: source) == .bundledStdlib)
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            guard case let .classType(type) = sema.types.kind(of: signature.returnType) else {
                Issue.record("Expected canonical floating range type for \(name)")
                continue
            }
            #expect(type.classSymbol == range)
            #expect(type.args == [.invariant(element)])
            #expect(type.nullability == .nonNull)
        }
    }

    private func checkFloatingFactoryCalls(_ ctx: CompilationContext) throws {
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, link) in [
            ("floatClosed", "__kk_float_rangeTo"), ("floatOpen", "__kk_float_rangeUntil"),
            ("doubleClosed", "__kk_double_rangeTo"), ("doubleOpen", "__kk_double_rangeUntil"),
            ("genericFloat", "__kk_float_rangeTo"), ("genericDouble", "__kk_double_rangeUntil"),
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.filter {
                guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link
                    && arguments.count == 2 && result != nil && !canThrow && thrownResult == nil
            }
            #expect(calls.count == 1, "\(name)")
        }
    }

    private func checkFloatingConsumerCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, link) in [
            ("probeClosed", "__kk_float_range_contains"),
            ("probeOpen", "__kk_double_range_contains"),
            ("safeOpen", "__kk_double_range_contains"),
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.filter {
                guard case let .call(symbol, callee, args, result, canThrow, thrownResult, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link
                    && args.count == 2 && result != nil && !canThrow && thrownResult == nil
            }
            #expect(calls.count == 1, "\(name)")
        }
        let closed = try #require(functions.first { ctx.interner.resolve($0.name) == "safeClosed" })
        let probe = closed.body.enumerated().filter { _, instruction in
            guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _) = instruction
            else { return false }
            return symbol == nil && ctx.interner.resolve(callee) == "__kk_floating_range_isEmpty_or_null"
                && arguments.count == 1 && result != nil && !canThrow && thrownResult == nil
        }
        let nullGuard = try #require(closed.body.firstIndex {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        #expect(probe.count == 1)
        for (index, _) in probe { #expect(nullGuard < index) }
        let erased = try #require(functions.first { ctx.interner.resolve($0.name) == "genericControl" })
        #expect(!erased.body.contains {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ["kk_box_int_static", "kk_unbox_int_static"].contains(ctx.interner.resolve(callee))
        })
        let ast = try #require(ctx.ast)
        let scalarChoices = ast.arena.exprs.enumerated().compactMap { index, expression -> SymbolID? in
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ctx.interner.resolve(name) == "scalarOnly" else { return nil }
            return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
        }
        #expect(scalarChoices.count == 2)
        #expect(Set(scalarChoices.compactMap { sema.symbols.functionSignature(for: $0)?.receiverType })
            == Set([sema.types.floatType, sema.types.doubleType]))
        let local = sema.bindings.callBindings.values.compactMap { binding -> SymbolID? in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.flags.contains(.localFunction),
                  ctx.interner.resolve(symbol.name) == "rangeTo" else { return nil }
            return symbol.id
        }
        #expect(local.count == 1)
        for symbol in local {
            #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.stringType)
        }
    }

    private func checkDispatch(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let prefix = ["kotlin", "ranges"].map(interner.intern)
        let range = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("OpenEndRange")]))
        if imported {
            #expect(sema.symbols.symbol(range)?.flags.contains(.importedLibrary) == true)
            #expect(!sema.symbols.isImportedStdlibSymbol(range))
            #expect(!sema.symbols.isSyntheticStubSymbol(range))
        } else {
            let file = try #require(sema.symbols.sourceFileID(for: range))
            #expect(ctx.sourceManager.origin(of: file) == .user)
        }
        let box = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Box")]))
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, owner, member, arity) in [
            ("direct", range, "isEmpty", 0), ("safe", range, "isEmpty", 0),
            ("directContains", range, "contains", 1), ("safeContains", range, "contains", 1),
            ("directDouble", range, "isEmpty", 0), ("safeDouble", range, "isEmpty", 0),
            ("directDoubleContains", range, "contains", 1), ("safeDoubleContains", range, "contains", 1),
            ("directFloat", range, "isEmpty", 0), ("safeFloat", range, "isEmpty", 0),
            ("directFloatContains", range, "contains", 1), ("safeFloatContains", range, "contains", 1),
            ("boxControl", box, "contains", 1),
        ] {
            let ownerInfo = try #require(sema.symbols.symbol(owner))
            let selected = try #require(sema.symbols.lookup(fqName: ownerInfo.fqName + [interner.intern(member)]))
            if imported {
                #expect(sema.symbols.symbol(selected)?.flags.contains(.importedLibrary) == true)
                #expect(!sema.symbols.isImportedStdlibSymbol(selected))
                #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            }
            let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
            let expectedDispatch = KIRDispatchKind.itableDynamic(
                interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: interner),
                methodSlot: slot
            )
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(symbol, _, _, arguments, _, _, _, dispatch) = instruction
                else { return false }
                return symbol == selected && arguments.count == arity && dispatch == expectedDispatch
            }
            #expect(calls.count == 1, "\(name)")
            #expect(!function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            if name.hasPrefix("safe") {
                let branch = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                if let call = calls.first { #expect(branch < call.offset) }
            }
        }
        for (name, member) in [("directConcrete", "isEmpty"), ("containsConcrete", "contains")] {
            let selected = try #require(sema.symbols.lookup(
                fqName: prefix + [interner.intern("Own"), interner.intern(member)]
            ))
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            #expect(function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
    }
}
