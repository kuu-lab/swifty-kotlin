@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Testing
import RuntimeABI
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
            // The selected interface parameter can contain an ordinary
            // implementation, not just a native range box. Keep its typed
            // carrier ABI behind the actual runtime representation probe.
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .call(symbol, callee, arguments, result, canThrow, thrown, _, _) = instruction
                else { return false }
                return symbol == nil && interner.resolve(callee) == "__kk_floating_range_" + member + "_or_null"
                    && arguments.count == arity && result != nil && !canThrow && thrown == nil
            }
            let virtuals = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(symbol, _, _, arguments, result, canThrow, _, dispatch) = instruction,
                      case .itableDynamic = dispatch else { return false }
                return symbol == selected && arguments.count == arity - 1 && result != nil && canThrow
            }
            #expect(calls.count == 1, "\(name)")
            #expect(virtuals.count == 1, "\(name)")
            let call = try #require(calls.first)
            let virtual = try #require(virtuals.first)
            #expect(call.offset < virtual.offset)
            if call.offset < virtual.offset {
                #expect(function.body[(call.offset + 1)..<virtual.offset].contains {
                    if case .jumpIfEqual = $0 { return true }; return false
                })
            }
            #expect(!function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(callee) == link
            }, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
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


extension UserRangeInterfaceDispatchTests {
    func checkFloatingEndpointConsumerCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let interner = ctx.interner
        let fq = ["kotlin", "ranges", "OpenEndRange"].map(interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fq))
        let functions = findAllKIRFunctions(in: kir)
        for (name, member, direct) in [
            ("endpointParamFloat", "start", "__kk_float_range_start"),
            ("endpointParamDouble", "endExclusive", "__kk_double_range_endInclusive"),
            ("endpointSafeFloat", "endExclusive", "__kk_float_range_endInclusive"),
            ("endpointSafeDouble", "start", "__kk_double_range_start"),
            ("endpointLocalFloat", "endExclusive", "__kk_float_range_endInclusive"),
            ("endpointLocalDouble", "start", "__kk_double_range_start"),
            ("endpointReceiver", "start", "__kk_float_range_start"),
            ("endpointReturnedFloat", "start", "__kk_float_range_start"),
            ("endpointReturnedDouble", "endExclusive", "__kk_double_range_endInclusive"),
            ("endpointSafeFactoryDouble", "endExclusive", "__kk_double_range_endInclusive"),
            ("endpointReturnedFactoryFloat", "start", "__kk_float_range_start"),
            ("endpointFactoryFloat", "start", "__kk_float_range_start"),
            ("endpointFactoryDouble", "endExclusive", "__kk_double_range_endInclusive"),
        ] {
            let property = try #require(sema.symbols.lookup(fqName: fq + [interner.intern(member)]))
            let source = try #require(sema.symbols.sourceFileID(for: property))
            #expect(ctx.sourceManager.origin(of: source) == .bundledStdlib)
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let directCalls = function.body.filter {
                guard case let .call(symbol, callee, args, result, canThrow, thrown, _, _) = $0 else { return false }
                return symbol == nil && interner.resolve(callee) == direct
                    && args.count == 1 && result != nil && !canThrow && thrown == nil
            }
            if name.hasPrefix("endpointFactory") {
                #expect(directCalls.count == 1)
                continue
            }
            #expect(directCalls.isEmpty, "\(name)")
            let slot = try #require(kirInterfacePropertyGetterSlot(
                interfaceProperty: property, interfaceSymbol: owner,
                sema: sema, interner: interner
            ))
            let dispatch = KIRDispatchKind.itableDynamic(
                interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: interner),
                methodSlot: slot
            )
            let probes = function.body.enumerated().filter { _, instruction in
                guard case let .call(symbol, callee, args, result, canThrow, thrown, _, _) = instruction
                else { return false }
                return symbol == nil && interner.resolve(callee) == "__kk_floating_range_endpoint_or_null"
                    && args.count == 2 && result != nil && !canThrow && thrown == nil
            }
            let virtuals = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(_, callee, _, args, result, _, _, kind) = instruction else { return false }
                return interner.resolve(callee) == "get" && args.isEmpty && result != nil && kind == dispatch
            }
            #expect(probes.count == 1 && virtuals.count == 1, "\(name)")
            let probe = try #require(probes.first)
            let virtual = try #require(virtuals.first)
            #expect(probe.offset < virtual.offset)
            if case let .call(_, _, args, _, _, _, _, _) = probe.element {
                let selector = member == "start"
                    ? RuntimeFloatingRangeEndpointSelector.openStart : .openEndExclusive
                #expect(function.body[..<probe.offset].contains {
                    if case let .constValue(result, .intLiteral(value)) = $0 {
                        return result == args[1] && value == Int64(selector.rawValue)
                    }
                    return false
                })
            }
            if name.contains("Safe") {
                let guardIndex = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }; return false
                })
                #expect(guardIndex < probe.offset)
            }
        }
    }
}
