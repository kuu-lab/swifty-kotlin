#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func testWorkerMemberLoweringRespectsSelectedExtensionOverloads() throws {
        let ctx = try kirContext(from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        package sample
        import kotlin.native.concurrent.Worker
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.Future
        fun Worker.execute(marker: String): String = marker
        fun Worker.requestTermination(marker: String): String = marker
        fun customExecute(w: Worker): String = w.execute("local")
        fun customTermination(w: Worker): String = w.requestTermination("local")
        fun normalExecute(w: Worker, seed: Int): Future<Int> =
            w.execute<Int, Int>(job = { it + 1 }, mode = TransferMode.SAFE, producer = { seed })
        fun increment(value: Int): Int = value + 1
        fun reference(w: Worker): Future<Int> = w.execute(TransferMode.SAFE, { 41 }, ::increment)
        fun Worker.currentId(): Future<Boolean> =
            execute(TransferMode.SAFE, { id }) { input -> Worker.current.id != input }
        fun normalTermination(w: Worker): Future<Unit> = w.requestTermination(false)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for (custom, probes, name, callee, arity) in [
            ("customExecute", ["normalExecute", "reference", "currentId"], "execute", "kk_worker_execute", 6),
            ("customTermination", ["normalTermination"], "requestTermination", "requestTermination", 2),
        ] {
            let extensionSymbol = try #require(ctx.symbol("sample.\(name)"))
            let customBody = try findKIRFunctionBody(named: custom, in: module, interner: ctx.interner)
            #expect(kirCalls(in: customBody).contains {
                $0.symbol == extensionSymbol && ctx.interner.resolve($0.callee) == name
            })
            let member = try #require(ctx.symbol("kotlin.native.concurrent.Worker.\(name)"))
            #expect(kirCalls(to: member, in: customBody).isEmpty)
            for probe in probes {
                let body = try findKIRFunctionBody(named: probe, in: module, interner: ctx.interner)
                let call = try #require(kirCalls(to: member, in: body).first, "\(probe)")
                #expect(ctx.interner.resolve(call.callee) == callee)
                #expect(call.arguments.count == arity)
            }
        }
    }

    @Test
    func testWorkerJobsStillRejectImplicitReceiverCaptures() throws {
        _ = try kirContext(
            from: """
            @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
            import kotlin.native.concurrent.TransferMode
            import kotlin.native.concurrent.Worker

            fun Worker.implicit() {
                execute(TransferMode.SAFE, { 7 }) { it + id }
            }
            class Owner(val delta: Int) {
                val Int.applyDelta: Int get() = this + delta
                fun memberExtension(worker: Worker) {
                    worker.execute(TransferMode.SAFE, { 7 }) { it.applyDelta }
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0430", count: 2)],
            includeStdlib: true
        )
    }

    @Test
    func testNativeConcurrentTopLevelFunctionsRetainBundledBodies() throws {
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)

        import kotlin.native.concurrent.Future
        import kotlin.native.concurrent.Worker
        import kotlin.native.concurrent.atomicLazy
        import kotlin.native.concurrent.freeze
        import kotlin.native.concurrent.waitForMultipleFutures
        import kotlin.native.concurrent.waitWorkerTermination
        import kotlin.native.concurrent.withWorker

        fun nativeConcurrentProbe(
            futures: Collection<Future<Int>>,
            worker: Worker
        ): Int {
            val lazyValue = atomicLazy { 42 }
            val frozen = lazyValue.value.freeze()
            waitForMultipleFutures(futures, 0)
            waitWorkerTermination(worker)
            return withWorker(null, true) { frozen }
        }
        """

        // Executable KIR includes bundled stdlib bodies; kirDump consumer
        // modules intentionally omit them in favor of the stdlib artifact.
        let context = try kirContext(from: source, emit: .executable, includeStdlib: true)

        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let consumerBody = try findKIRFunctionBody(
            named: "nativeConcurrentProbe",
            in: module,
            interner: context.interner
        )
        let consumerCallees = Set(extractCallees(from: consumerBody, interner: context.interner))
        for callee in [
            "atomicLazy", "freeze", "waitForMultipleFutures",
            "waitWorkerTermination", "withWorker",
        ] {
            #expect(
                consumerCallees.contains(callee),
                "Expected consumer KIR to retain source call to \(callee); got \(consumerCallees)"
            )
        }

        let package = ["kotlin", "native", "concurrent"]
        let functions = findAllKIRFunctions(in: module)

        // Inspect internal declarations in the bundled bodies without having the consumer call them.
        let internalNames = [
            "attachObjectGraphInternal", "consumeFuture", "detachObjectGraphInternal", "executeImpl",
        ]
        for name in internalNames + ["waitForMultipleFutures", "waitWorkerTermination", "withWorker"] {
            let symbols = sema.symbols.lookupAll(
                fqName: (package + [name]).map(context.interner.intern)
            ).filter { symbol in
                guard let fileID = sema.symbols.sourceFileID(for: symbol) else {
                    return false
                }
                return context.sourceManager.path(of: fileID)
                    .hasPrefix("__bundled_kotlin/native/concurrent/")
            }.filter { symbol in
                sema.symbols.functionSignature(for: symbol)?.receiverType == nil
            }
            let symbol = try #require(symbols.first, "Expected source symbol for \(name)")
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(
                sema.symbols.symbol(symbol)?.visibility == (internalNames.contains(name) ? .internal : .public),
                "Expected the bundled visibility boundary for \(name)"
            )
            #expect(functions.contains { $0.symbol == symbol && !$0.body.isEmpty },
                    "Expected a bundled KIR body for \(name)")
        }
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testNativeCpuArchitectureUsesSourceOrderAndGeneratedEnumAPIs() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.CpuArchitecture

        fun main() {
            println(CpuArchitecture.entries.size)
            println(CpuArchitecture.values().size)
            println(CpuArchitecture.valueOf("ARM64"))
            println(CpuArchitecture.ARM64.bitness)
        }
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "CpuArchitecture enum APIs should lower without diagnostics"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cpuArchitectureFQName = [
            interner.intern("kotlin"),
            interner.intern("native"),
            interner.intern("CpuArchitecture"),
        ]
        let cpuArchitectureSymbol = try #require(sema.symbols.lookup(fqName: cpuArchitectureFQName))
        #expect(sema.symbols.isSourceBackedSymbol(cpuArchitectureSymbol))

        let entryNames = sema.symbols.children(ofFQName: cpuArchitectureFQName)
            .compactMap { symbolID -> SemanticSymbol? in
                guard let symbol = sema.symbols.symbol(symbolID), symbol.kind == .field else {
                    return nil
                }
                return symbol
            }
            .sorted { $0.id.rawValue < $1.id.rawValue }
            .map { interner.resolve($0.name) }
        #expect(
            entryNames == ["UNKNOWN", "ARM32", "ARM64", "X86", "X64", "MIPS32", "MIPSEL32", "WASM32"],
            "CpuArchitecture entries must retain Kotlin 2.3.10 source order"
        )

        let bitnessSymbol = try #require(
            sema.symbols.lookup(fqName: cpuArchitectureFQName + [interner.intern("bitness")])
        )
        #expect(sema.symbols.isSourceBackedSymbol(bitnessSymbol))
        #expect(sema.symbols.propertyType(for: bitnessSymbol) == sema.types.intType)

        let module = try #require(ctx.kir)
        #expect(
            module.arena.declarations.contains { declaration in
                guard case let .nominalType(nominal) = declaration else { return false }
                return nominal.symbol == cpuArchitectureSymbol
            },
            "CpuArchitecture must retain its source-backed nominal identity in KIR"
        )

        let bitnessName = try #require(sema.symbols.symbol(bitnessSymbol)?.name)
        let helperName = interner.intern(EnumPropertyHelperNames.getterPrefix + interner.resolve(bitnessName))
        let helperDecl = module.arena.declarations.contains { declaration in
            guard case let .function(function) = declaration else { return false }
            return function.name == helperName
        }
        #expect(
            helperDecl,
            "Skipped bundled enum must still get its constructor-property helper synthesized"
        )
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        for instruction in mainBody {
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  interner.resolve(callee).hasPrefix(EnumPropertyHelperNames.getterPrefix)
            else {
                continue
            }
            #expect(symbol != nil, "enum constructor-property call must carry the helper symbol")
        }
    }

    @Test
    func testNativeCpuArchitectureNominalIsRetainedForPlatformPropertyType() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.Platform

        fun main() {
            val cpuArchitecture = Platform.cpuArchitecture
            println(cpuArchitecture)
        }
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Platform.cpuArchitecture should lower without diagnostics"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let cpuArchitectureFQName = [
            interner.intern("kotlin"),
            interner.intern("native"),
            interner.intern("CpuArchitecture"),
        ]
        let cpuArchitectureSymbol = try #require(sema.symbols.lookup(fqName: cpuArchitectureFQName))
        #expect(sema.symbols.isSourceBackedSymbol(cpuArchitectureSymbol))

        let module = try #require(ctx.kir)
        #expect(
            module.arena.declarations.contains { declaration in
                guard case let .nominalType(nominal) = declaration else { return false }
                return nominal.symbol == cpuArchitectureSymbol
            },
            "Platform.cpuArchitecture must retain the source-backed CpuArchitecture nominal in consumer KIR"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testNativeMemoryModelGeneratedEnumMembersKeepExactContract() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.MemoryModel

        fun main() {
            val entries = MemoryModel.entries
            val values = MemoryModel.values()
            val strict = MemoryModel.valueOf("STRICT")
            println(entries)
            println(values)
            println(strict)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let memoryModelFQName = [
            interner.intern("kotlin"),
            interner.intern("native"),
            interner.intern("MemoryModel"),
        ]
        let memoryModel = try #require(sema.symbols.lookup(fqName: memoryModelFQName))
        let memoryModelType = sema.types.make(.classType(ClassType(
            classSymbol: memoryModel,
            args: [],
            nullability: .nonNull
        )))

        let annotations = sema.symbols.annotations(for: memoryModel)
        #expect(annotations.contains {
            $0.annotationFQName == "kotlin.experimental.ExperimentalNativeApi"
        })
        #expect(annotations.contains {
            $0.annotationFQName == "kotlin.Deprecated"
                && $0.arguments.contains {
                    $0.contains("MemoryModel.EXPERIMENTAL")
                }
        })

        let values = try #require(
            sema.symbols.lookup(fqName: memoryModelFQName + [interner.intern("values")])
        )
        let companionSymbol = try #require(sema.symbols.companionObjectSymbol(for: memoryModel))
        let companionFQName = try #require(sema.symbols.symbol(companionSymbol)?.fqName)
        let valueOf = try #require(
            sema.symbols.lookup(fqName: companionFQName + [interner.intern("valueOf")])
        )
        let entries = try #require(
            sema.symbols.lookup(fqName: memoryModelFQName + [interner.intern("entries")])
        )
        let valuesSignature = try #require(sema.symbols.functionSignature(for: values))
        let valueOfSignature = try #require(sema.symbols.functionSignature(for: valueOf))

        #expect(sema.symbols.symbol(values)?.flags.contains(.static) == true)
        #expect(sema.symbols.symbol(valueOf)?.flags.contains(.static) == true)
        #expect(sema.symbols.symbol(entries)?.flags.contains(.static) == true)
        #expect(valuesSignature.receiverType == nil)
        #expect(valuesSignature.parameterTypes.isEmpty)
        #expect(valueOfSignature.receiverType == sema.types.make(.classType(ClassType(
            classSymbol: companionSymbol,
            args: [],
            nullability: .nonNull
        ))))
        #expect(valueOfSignature.parameterTypes == [sema.types.stringType])
        #expect(valueOfSignature.returnType == memoryModelType)

        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        let mainCallees = extractCallees(from: mainBody, interner: interner)
        #expect(mainCallees.contains("entries$get"))
        #expect(mainCallees.contains("values"))
        #expect(mainCallees.contains("valueOf"))
        #expect(!mainCallees.contains(where: { $0.hasPrefix(EnumPropertyHelperNames.getterPrefix) }))

        let valueOfFunction = try findKIRFunction(named: "valueOf", in: module, interner: interner)
        #expect(valueOfFunction.params.count == 2)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testNativeOsFamilyUsesSourceOrderAndGeneratedEnumAPIs() throws {
        let source = try repositoryFileSource(
            "Tests/CompilerCoreTests/GoldenCases/Sema/stdlib_kotlin_native_OsFamily_OsFamily_n.kt",
            file: #filePath
        )

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "OsFamily enum APIs should lower without diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let osFamilyFQName = [
            interner.intern("kotlin"),
            interner.intern("native"),
            interner.intern("OsFamily"),
        ]
        let osFamilySymbol = try #require(sema.symbols.lookup(fqName: osFamilyFQName))
        #expect(sema.symbols.symbol(osFamilySymbol)?.kind == .enumClass)
        #expect(sema.symbols.isSourceBackedSymbol(osFamilySymbol))
        #expect(
            sema.symbols.annotations(for: osFamilySymbol).contains {
                $0.annotationFQName == "kotlin.experimental.ExperimentalNativeApi"
            }
        )

        let entryNames = sema.symbols.children(ofFQName: osFamilyFQName)
            .compactMap { symbolID -> SemanticSymbol? in
                guard let symbol = sema.symbols.symbol(symbolID), symbol.kind == .field else {
                    return nil
                }
                return symbol
            }
            .sorted { $0.id.rawValue < $1.id.rawValue }
            .map { interner.resolve($0.name) }
        let expectedEntryNames = [
            "UNKNOWN", "MACOSX", "IOS", "LINUX", "WINDOWS",
            "ANDROID", "WASM", "TVOS", "WATCHOS",
        ]
        #expect(
            entryNames == expectedEntryNames,
            "OsFamily entries must retain Kotlin 2.3.10 source order"
        )

        let valuesSymbol = try #require(
            sema.symbols.lookup(fqName: osFamilyFQName + [interner.intern("values")])
        )
        #expect(sema.symbols.symbol(valuesSymbol)?.kind == .function)
        #expect(sema.symbols.functionSignature(for: valuesSymbol)?.parameterTypes.isEmpty == true)

        let companionSymbol = try #require(sema.symbols.companionObjectSymbol(for: osFamilySymbol))
        let companionFQName = try #require(sema.symbols.symbol(companionSymbol)?.fqName)
        let valueOfSymbol = try #require(
            sema.symbols.lookup(fqName: companionFQName + [interner.intern("valueOf")])
        )
        #expect(sema.symbols.symbol(valueOfSymbol)?.kind == .function)
        #expect(sema.symbols.functionSignature(for: valueOfSymbol)?.parameterTypes.count == 1)

        let entriesSymbol = try #require(
            sema.symbols.lookup(fqName: osFamilyFQName + [interner.intern("entries")])
        )
        #expect(sema.symbols.symbol(entriesSymbol)?.kind == .property)

        let module = try #require(ctx.kir)
        let classSuffix = NameMangler.enumClassNameSuffix(for: osFamilyFQName, interner: interner)
        for (expectedOrdinal, entryName) in expectedEntryNames.enumerated() {
            let ordinalFunction = try findKIRFunction(
                named: "\(entryName)$enumOrdinal$\(classSuffix)",
                in: module,
                interner: interner
            )
            let ordinalConstants = ordinalFunction.body.compactMap { instruction -> Int64? in
                guard case let .constValue(_, .intLiteral(value)) = instruction else {
                    return nil
                }
                return value
            }
            #expect(
                ordinalConstants.contains(Int64(expectedOrdinal)),
                "\(entryName) must retain ordinal \(expectedOrdinal): \(ordinalConstants)"
            )
        }
        #expect(
            module.arena.declarations.contains { declaration in
                guard case let .nominalType(nominal) = declaration else { return false }
                return nominal.symbol == osFamilySymbol
            },
            "OsFamily must retain its source-backed nominal identity in KIR"
        )
    }

    @Test
    func testNativeOsFamilyNominalIsRetainedForPlatformPropertyType() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.Platform

        fun main() {
            val osFamily = Platform.osFamily
            println(osFamily)
        }
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Platform.osFamily should lower without diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let osFamilyFQName = [
            interner.intern("kotlin"),
            interner.intern("native"),
            interner.intern("OsFamily"),
        ]
        let osFamilySymbol = try #require(sema.symbols.lookup(fqName: osFamilyFQName))
        #expect(sema.symbols.isSourceBackedSymbol(osFamilySymbol))

        let module = try #require(ctx.kir)
        #expect(
            module.arena.declarations.contains { declaration in
                guard case let .nominalType(nominal) = declaration else { return false }
                return nominal.symbol == osFamilySymbol
            },
            "Platform.osFamily must retain the source-backed OsFamily nominal in consumer KIR"
        )
    }
}
#endif
