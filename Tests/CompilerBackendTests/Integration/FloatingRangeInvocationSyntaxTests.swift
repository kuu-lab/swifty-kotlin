@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FloatingRangeInvocationSyntaxTests {
    @Test(arguments: ["(1.0..3.0)", "(1.0f..3.0f)", "(1.0..<3.0)", "(1.0f..<3.0f)"], [false, true])
    func bareFloatingEmptinessRequiresInvocation(receiver: String, safe: Bool) throws {
        let prefix = receiver + (safe ? "?." : ".")
        for invoked in [false, true] {
            let path = "/virtual/floating-invocation.kt"
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let source = "fun probe() = " + prefix + "isEmpty" + (invoked ? "()" : "")
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try CompilerTestSupport.runSema(ctx)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                switch expr {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard ctx.interner.resolve(name) == "isEmpty" else { return nil }
                    return ExprID(rawValue: Int32(index))
                default: return nil
                }
            }
            try #require(calls.count == 1)
            let call = calls[0]
            #expect(ast.arena.isExplicitCall(call) == invoked)
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.identifierSymbol(for: call) == nil)
            if invoked {
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                #expect(sema.bindings.exprType(for: call) == (safe
                    ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType))
            } else {
                #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
            }
        }
    }

    @Test(arguments: [false, true])
    func authoredFloatingPropertyAndFunctionRemainDistinct(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("FloatingRangeSyntax.kklib")
        let providerPath = "/virtual/floating-owner.kt"
        let provider = """
            package kotlin.ranges
            interface ClosedFloatingPointRange<T> {
                val isEmpty: String
                fun isEmpty(): Boolean
                operator fun contains(value: T): Boolean
            }
            interface OpenEndRange<T> {
                val isEmpty: String
                fun isEmpty(): Boolean
                operator fun contains(value: T): Boolean
            }
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "FloatingRangeSyntax", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        let path = "/virtual/floating-client.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [path] : [providerPath, path],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        let source = """
            package client
            import kotlin.ranges.ClosedFloatingPointRange
            import kotlin.ranges.OpenEndRange
            fun a(r:ClosedFloatingPointRange<Double>):String=r.isEmpty
            fun b(r:ClosedFloatingPointRange<Float>?):String?=r?.isEmpty
            fun c(r:OpenEndRange<Double>):String=r.isEmpty
            fun d(r:OpenEndRange<Float>?):String?=r?.isEmpty
            fun e(r:ClosedFloatingPointRange<Double>):Boolean=r.isEmpty()
            fun f(r:OpenEndRange<Float>?):Boolean?=r?.isEmpty()
            fun g(r:ClosedFloatingPointRange<Double>):Boolean=r.contains(2.0)
            fun h(r:OpenEndRange<Float>?):Boolean?=r?.contains(2.0f)
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for owner in ["ClosedFloatingPointRange", "OpenEndRange"] {
            let fq = ["kotlin", "ranges", owner, "isEmpty"].map(ctx.interner.intern)
            let property = try #require(sema.symbols.lookupAll(fqName: fq).first {
                sema.symbols.symbol($0)?.kind == .property
            })
            let function = try #require(sema.symbols.lookupAll(fqName: fq).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            let membership = try #require(sema.symbols.lookup(fqName:
                ["kotlin", "ranges", owner, "contains"].map(ctx.interner.intern)))
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.symbols.isSourceBackedSymbol(membership))
            let propertyReads = sema.bindings.identifierSymbols.filter { $0.value == property }.keys
            #expect(propertyReads.count == 2)
            #expect(Set(propertyReads.compactMap { sema.bindings.exprType(for: $0) })
                == Set([sema.types.stringType, sema.types.makeNullable(sema.types.stringType)]))
            for symbol in [function, membership] {
                let calls = sema.bindings.callBindings.filter { $0.value.chosenCallee == symbol }
                #expect(calls.count == 1)
                let expected = owner == "OpenEndRange"
                    ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType
                #expect(calls.keys.allSatisfy { sema.bindings.exprType(for: $0) == expected })
            }
        }
    }
}

extension UserRangeInterfaceDispatchTests {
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
            class OwnFloat : OpenEndRange<Float> {
                override val start: Float = 0.0f
                override val endExclusive: Float = 1.0f
                override fun contains(value: Float): Boolean = value == 9.0f
                override fun isEmpty(): Boolean = true
            }
            class OwnDouble : OpenEndRange<Double> {
                override val start: Double = 0.0
                override val endExclusive: Double = 1.0
                override fun contains(value: Double): Boolean = value == 9.0
                override fun isEmpty(): Boolean = true
            }
            fun ownFloat(): OpenEndRange<Float> = OwnFloat()
            fun ownDouble(): OpenEndRange<Double> = OwnDouble()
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
            fun probeOpenFloat(): Boolean = 2.0f in floatOpen()
            fun openCallDouble(): Boolean = doubleOpen().contains(2.0)
            fun openEmptyFloat(): Boolean = floatOpen().isEmpty()
            fun openSafeFloat(): Boolean? = floatOpen()?.contains(2.0f)
            fun openSafeDoubleEmpty(): Boolean? = doubleOpen()?.isEmpty()
            fun userInFloat(): Boolean = 9.0f in ownFloat()
            fun userInDouble(): Boolean = 9.0 in ownDouble()
            fun userContainsDouble(): Boolean = ownDouble().contains(9.0)
            fun userContainsFloat(): Boolean = ownFloat().contains(9.0f)
            fun userEmptyFloat(): Boolean = ownFloat().isEmpty()
            fun userEmptyDouble(): Boolean = ownDouble().isEmpty()
            fun userSafeContainsFloat(): Boolean? = ownFloat()?.contains(9.0f)
            fun userSafeEmptyDouble(): Boolean? = ownDouble()?.isEmpty()
            fun safeOpen(r: OpenEndRange<Double>?): Boolean? = r?.contains(2.0)
            fun paramFloat(r: OpenEndRange<Float>): Boolean = r.contains(9.0f)
            fun paramDouble(r: OpenEndRange<Double>): Boolean = r.isEmpty()
            fun paramSafeDouble(r: OpenEndRange<Double>?): Boolean? = r?.contains(9.0)
            fun localFloat(): Boolean {
                val r: OpenEndRange<Float> = ownFloat()
                return r.contains(9.0f)
            }
            fun localDouble(): Boolean {
                val r: OpenEndRange<Double> = ownDouble()
                return r.isEmpty()
            }
            fun localSafeDouble(): Boolean? {
                val r: OpenEndRange<Double>? = ownDouble()
                return r?.contains(9.0)
            }
            fun OpenEndRange<Float>.extensionFloat(): Boolean = this.contains(9.0f)
            fun localFactoryFloat(): Boolean {
                val r: OpenEndRange<Float> = 1.0f..<3.0f
                return 2.0f in r
            }
            fun directFactoryFloat(): Boolean = (1.0f..<3.0f).contains(2.0f)
            fun directFactoryDouble(): Boolean = 2.0 in (1.0..<3.0)
            fun safeClosed(r: ClosedFloatingPointRange<Float>?): Boolean? = r?.isEmpty()
            fun endpointParamFloat(r: OpenEndRange<Float>): Float = r.start
            fun endpointParamDouble(r: OpenEndRange<Double>): Double = r.endExclusive
            fun endpointSafeFloat(r: OpenEndRange<Float>?): Float? = r?.endExclusive
            fun endpointSafeDouble(r: OpenEndRange<Double>?): Double? = r?.start
            fun endpointLocalFloat(): Float { val r: OpenEndRange<Float> = ownFloat(); return r.endExclusive }
            fun endpointLocalDouble(): Double { val r: OpenEndRange<Double> = ownDouble(); return r.start }
            fun OpenEndRange<Float>.endpointReceiver(): Float = this.start
            fun endpointReturnedFloat(): Float = ownFloat().start
            fun endpointReturnedDouble(): Double = ownDouble().endExclusive
            fun endpointFactoryFloat(): Float = (1.0f..<3.0f).start
            fun endpointFactoryDouble(): Double = (1.0..<3.0).endExclusive
            fun endpointSafeFactoryDouble(): Double? = doubleOpen()?.endExclusive
            fun endpointReturnedFactoryFloat(): Float = floatOpen().start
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
        try checkFloatingConsumerCalls(client, imported: imported)
        try checkFloatingEndpointConsumerCalls(client)
        try LoweringPhase().run(client)
        try checkFloatingConsumerCalls(client, imported: imported)
        try checkFloatingEndpointConsumerCalls(client)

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
            ("ownFloat", "OpenEndRange", sema.types.floatType),
            ("ownDouble", "OpenEndRange", sema.types.doubleType),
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

    private func checkFloatingConsumerCalls(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, directLink, arity) in [
            ("probeClosed", "__kk_float_range_contains", 2),
            ("probeOpen", "__kk_double_range_contains", 2),
            ("probeOpenFloat", "__kk_float_range_contains", 2),
            ("openCallDouble", "__kk_double_range_contains", 2),
            ("openEmptyFloat", "__kk_float_range_isEmpty", 1),
            ("openSafeFloat", "__kk_float_range_contains", 2),
            ("openSafeDoubleEmpty", "__kk_double_range_isEmpty", 1),
            ("userInFloat", "__kk_float_range_contains", 2),
            ("userInDouble", "__kk_double_range_contains", 2),
            ("userContainsDouble", "__kk_double_range_contains", 2),
            ("userContainsFloat", "__kk_float_range_contains", 2),
            ("userEmptyFloat", "__kk_float_range_isEmpty", 1),
            ("userEmptyDouble", "__kk_double_range_isEmpty", 1),
            ("userSafeContainsFloat", "__kk_float_range_contains", 2),
            ("userSafeEmptyDouble", "__kk_double_range_isEmpty", 1),
            ("safeOpen", "__kk_double_range_contains", 2),
            ("paramFloat", "__kk_float_range_contains", 2),
            ("paramDouble", "__kk_double_range_isEmpty", 1),
            ("paramSafeDouble", "__kk_double_range_contains", 2),
            ("localFloat", "__kk_float_range_contains", 2),
            ("localDouble", "__kk_double_range_isEmpty", 1),
            ("localSafeDouble", "__kk_double_range_contains", 2),
            ("extensionFloat", "__kk_float_range_contains", 2),
            ("localFactoryFloat", "__kk_float_range_contains", 2),
            ("directFactoryFloat", "__kk_float_range_contains", 2),
            ("directFactoryDouble", "__kk_double_range_contains", 2),
        ] {
            let dynamic = name == "probeClosed" ? imported : !name.hasPrefix("directFactory")
            let member = arity == 2 ? "contains" : "isEmpty"
            let link = dynamic ? "__kk_floating_range_" + member + "_or_null" : directLink
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .call(symbol, callee, args, result, canThrow, thrownResult, _, _) = instruction
                else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == link
                    && args.count == arity && result != nil && !canThrow && thrownResult == nil
            }
            #expect(calls.count == 1, "\(name)")
            if dynamic {
                let ownerName = name == "probeClosed" ? "ClosedFloatingPointRange" : "OpenEndRange"
                let fq = ["kotlin", "ranges", ownerName].map(ctx.interner.intern)
                let owner = try #require(sema.symbols.lookup(fqName: fq))
                let selected = try #require(sema.symbols.lookup(fqName: fq + [ctx.interner.intern(member)]))
                let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
                let dispatch = KIRDispatchKind.itableDynamic(
                    interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: ctx.interner),
                    methodSlot: slot
                )
                let virtual = function.body.enumerated().filter { _, instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, kind) = instruction else { return false }
                    return symbol == selected && args.count == arity - 1 && kind == dispatch
                }
                #expect(virtual.count == 1)
                if let probe = calls.first, let fallback = virtual.first {
                    #expect(probe.offset < fallback.offset)
                    if probe.offset < fallback.offset {
                        let arm = function.body[(probe.offset + 1)..<fallback.offset]
                        #expect(arm.contains { if case .jumpIfEqual = $0 { return true }; return false })
                        if arity == 2 && name != "probeClosed",
                           case let .virtualCall(_, _, _, args, _, _, _, _) = fallback.element
                        {
                            #expect(arm.contains {
                                guard case let .call(_, callee, _, boxed, _, _, _, _) = $0 else { return false }
                                return ctx.interner.resolve(callee).hasPrefix(name.contains("Float") ? "kk_box_float" : "kk_box_double")
                                    && boxed == args.first
                            })
                        }
                    }
                }
            }
            #expect(!function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                let text = ctx.interner.resolve(callee)
                return ["__kk_range_contains", "__kk_range_isEmpty"].contains(text)
                    || (dynamic && text == directLink)
            })
            if name.contains("Safe") || name == "safeOpen" {
                let guardIndex = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                for (index, _) in calls { #expect(guardIndex < index) }
            }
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
            return ["__kk_box_int_static", "__kk_unbox_int_static"].contains(ctx.interner.resolve(callee))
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
}
