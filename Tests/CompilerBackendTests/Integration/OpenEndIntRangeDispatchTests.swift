@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension UserRangeInterfaceDispatchTests {
    @Test(arguments: [false, true], [false, true])
    func linkedIntRangeMembersUseTheSelectedInterfaceForUserValues(imported: Bool, wasm: Bool) throws {
        let bundled = [
            "kotlin/Comparable.kt",
            "kotlin/internal/Annotations.kt",
            "kotlin/ranges/ClosedRange/ClosedRange.kt",
            "kotlin/ranges/ClosedFloatingPointRange/ClosedFloatingPointRange.kt",
            "kotlin/ranges/OpenEndRange/OpenEndRange.kt",
        ]
        let provider = """
            package intprovider
            class OwnInt : OpenEndRange<Int> {
                override val start: Int = 0
                override val endExclusive: Int = 1
                override fun contains(value: Int): Boolean = value == 9
                override fun isEmpty(): Boolean = true
            }
            fun ownInt(): OpenEndRange<Int> = OwnInt()
            """
        let consumer = """
            import intprovider.*

            private var evaluations = 0
            fun argument(): Int {
                evaluations += 1
                return 9
            }
            fun direct(r: OpenEndRange<Int>): Boolean = r.contains(9)
            fun member(r: OpenEndRange<Int>): Boolean = 9 in r
            fun negated(r: OpenEndRange<Int>): Boolean = 7 !in r
            fun empty(r: OpenEndRange<Int>): Boolean = r.isEmpty()
            fun safe(r: OpenEndRange<Int>?): Boolean? = r?.contains(argument())
            fun safeEmpty(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
            fun local(): Boolean {
                val r: OpenEndRange<Int> = ownInt()
                return r.contains(9)
            }
            fun OpenEndRange<Int>.extensionContains(): Boolean = this.contains(9)
            fun returned(): Boolean = ownInt().contains(9)
            fun returnedEmpty(): Boolean = ownInt().isEmpty()
            operator fun OpenEndRange<Int>.contains(value: String): Boolean = value == "yes"
            fun lexical(r: OpenEndRange<Int>): Boolean = r.contains("yes")
            fun directStart(r: OpenEndRange<Int>): Int = r.start
            fun directEnd(r: OpenEndRange<Int>): Int = r.endExclusive
            fun safeStart(r: OpenEndRange<Int>?): Int? = r?.start
            fun safeEnd(r: OpenEndRange<Int>?): Int? = r?.endExclusive
            fun localStart(): Int {
                val r: OpenEndRange<Int> = ownInt()
                return r.start
            }
            fun OpenEndRange<Int>.extensionEnd(): Int = this.endExclusive
            fun returnedStart(): Int = ownInt().start
            fun returnedEnd(): Int = ownInt().endExclusive
            fun main() {
                val r = ownInt()
                if (!direct(r)) null!!
                if (!member(r)) null!!
                if (!negated(r)) null!!
                if (!empty(r)) null!!
                if (safe(r) != true) null!!
                if (safeEmpty(r) != true) null!!
                if (safe(null) != null) null!!
                if (safeEmpty(null) != null) null!!
                if (evaluations != 1) null!!
                if (!local()) null!!
                if (!r.extensionContains()) null!!
                if (!returned()) null!!
                if (!returnedEmpty()) null!!
                if (!lexical(r)) null!!
                if (directStart(r) != 0) null!!
                if (directEnd(r) != 1) null!!
                if (safeStart(r) != 0) null!!
                if (safeEnd(r) != 1) null!!
                if (safeStart(null) != null) null!!
                if (safeEnd(null) != null) null!!
                if (localStart() != 0) null!!
                if (r.extensionEnd() != 1) null!!
                if (returnedStart() != 0) null!!
                if (returnedEnd() != 1) null!!
            }
            """
        let target = wasm ? TargetTriple.wasmWASI : CompilerTestSupport.defaultTargetTriple()
        let producer = try makeCompilationContext(
            inputs: ["Provider.kt"], bundledStdlibFiles: bundled,
            moduleName: "IntProvider", emit: .library, target: target
        )
        let library = producer.options.outputPath + ".kklib"
        defer { try? FileManager.default.removeItem(atPath: library) }
        if imported {
            _ = producer.sourceManager.addFile(path: "Provider.kt", contents: Data(provider.utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(FileManager.default.fileExists(atPath: library + "/metadata.bin"))
        }
        let ctx = try makeCompilationContext(
            inputs: imported ? ["Client.kt"] : ["Provider.kt", "Client.kt"],
            bundledStdlibFiles: bundled, emit: wasm ? .executable : .object,
            searchPaths: imported ? [library] : [], target: target
        )
        if !imported {
            _ = ctx.sourceManager.addFile(path: "Provider.kt", contents: Data(provider.utf8))
        }
        _ = ctx.sourceManager.addFile(path: "Client.kt", contents: Data(consumer.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkIntRangeDispatch(ctx)
        try LoweringPhase().run(ctx)
        try checkIntRangeDispatch(ctx)
        let output = ctx.options.outputPath + (wasm ? ".wasm" : ".o")
        defer { try? FileManager.default.removeItem(atPath: output) }
        try CodegenPhase().run(ctx)
        let bytes = try Data(contentsOf: URL(fileURLWithPath: output))
        #expect(!bytes.isEmpty)
        if wasm, let run = try WasmCodegenTests().runUnderNode(Array(bytes)) {
            #expect(run.status == 0, Comment(rawValue: run.stderr))
        }
    }

    private func checkIntRangeDispatch(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        let ownerName = ["kotlin", "ranges", "OpenEndRange"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: ownerName))
        let probe = ctx.interner.intern("__kk_int_range_box_or_null")
        for name in ["directStart", "directEnd", "safeStart", "safeEnd", "localStart",
                     "extensionEnd", "returnedStart", "returnedEnd"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let body = function.body
            let exclusive = name.hasSuffix("End")
            let propertyName = ctx.interner.intern(exclusive ? "endExclusive" : "start")
            let property = try #require(sema.symbols.lookup(fqName: ownerName + [propertyName]))
            let slot = try #require(kirInterfacePropertyGetterSlot(
                interfaceProperty: property, interfaceSymbol: owner, sema: sema, interner: ctx.interner
            ))
            let dispatch = KIRDispatchKind.itableDynamic(
                interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: ctx.interner),
                methodSlot: slot
            )
            let index = try #require(body.firstIndex {
                guard case let .call(nil, callee, args, _, false, nil, _, _) = $0 else { return false }
                return callee == probe && args.count == 1
            })
            let direct = try #require(body.firstIndex {
                guard case let .call(nil, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == (exclusive ? "__kk_range_endExclusive" : "__kk_range_first")
                    && canThrow == exclusive && args.count == 1
            })
            let virtual = try #require(body.firstIndex {
                guard case let .virtualCall(symbol, _, _, args, _, _, _, kind) = $0 else { return false }
                return symbol == SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                    && args.isEmpty && kind == dispatch
            })
            try #require(index < direct && direct < virtual)
            #expect(body[direct..<virtual].contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "kk_box_int"
            })
            #expect(!body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "__kk_floating_range_endpoint_or_null"
            })
            if name.hasPrefix("safe") {
                #expect(body[..<index].contains {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
            }
        }
        for name in ["direct", "member", "negated", "empty", "safe", "safeEmpty", "local",
                     "extensionContains", "returned", "returnedEmpty", "lexical"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let body = function.body
            let probes = body.indices.filter {
                guard case let .call(nil, callee, args, result, false, nil, _, _) = body[$0] else { return false }
                return callee == probe && args.count == 1 && result != nil
            }
            if name == "lexical" {
                #expect(probes.isEmpty)
                continue
            }
            try #require(probes.count == 1, "\(name)")
            let index = probes[0]
            let empty = ["empty", "safeEmpty", "returnedEmpty"].contains(name)
            let member = empty ? "isEmpty" : "contains"
            let selected = try #require(sema.symbols.lookup(fqName: ownerName + [ctx.interner.intern(member)]))
            let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
            let dispatch = KIRDispatchKind.itableDynamic(
                interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: ctx.interner),
                methodSlot: slot
            )
            let direct = try #require(body.firstIndex {
                guard case let .call(nil, callee, args, _, false, nil, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "__kk_range_" + member && args.count == (empty ? 1 : 2)
            })
            let virtual = try #require(body.firstIndex {
                guard case let .virtualCall(symbol, _, _, args, _, true, _, kind) = $0 else { return false }
                return symbol == selected && kind == dispatch && args.count == (empty ? 0 : 1)
            })
            try #require(index < direct && direct < virtual)
            #expect(body[index..<direct].contains {
                if case .jumpIfEqual = $0 { return true }
                return false
            })
            if !empty {
                #expect(body[direct..<virtual].contains {
                    guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                    return ctx.interner.resolve(callee) == "kk_box_int"
                })
            }
            if name == "safe" || name == "safeEmpty" {
                #expect(body[..<index].contains {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
            }
        }
    }
}
