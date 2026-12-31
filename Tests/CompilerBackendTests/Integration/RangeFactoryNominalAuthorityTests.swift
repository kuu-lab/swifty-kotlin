@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct RangeFactoryNominalAuthorityTests {
    @Test(arguments: ["bare", "factorySource", "factoryArtifact", "realSource", "realArtifact",
                      "mixedSource", "mixedArtifact"])
    func rangeFactoryResultsRequireActualNominalOwners(mode: String) throws {
        let bare = mode == "bare"
        let factory = mode.hasPrefix("factory")
        let real = mode.hasPrefix("real")
        let imported = mode.hasSuffix("Artifact")
        let provider: String? = if bare {
            nil
        } else if factory {
            """
            package kotlin.ranges
            fun IntRange(): String = "factory"
            fun LongRange(): String = "wide"
            fun CharRange(): String = "char"
            fun ClosedRange(): String = "closed"
            fun OpenEndRange(): String = "open"
            """
        } else if real {
            """
            package kotlin.ranges
            interface ClosedRange<T> { fun closed(): T }
            interface OpenEndRange<T> { fun opened(): T }
            class IntRange: ClosedRange<Int>, OpenEndRange<Int> {
                override fun closed(): Int = 1
                override fun opened(): Int = 2
            }
            class LongRange
            class CharRange
            """
        } else {
            """
            package kotlin.ranges
            class IntRange
            class LongRange
            class CharRange
            fun ClosedRange(): String = "closed"
            fun OpenEndRange(): String = "open"
            """
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RangeOwners.kklib")
        let providerPath = "/virtual/range-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "RangeOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(try #require(provider).utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        let source = """
            package client
            fun ints() = 1..3
            fun longs() = 1L..3L
            fun chars() = 'a'..'c'
            fun opens() = 1..<3
            """ + (factory ? "\nfun ordinary(): String = kotlin.ranges.IntRange()" : "")
        let path = "/virtual/range-consumer.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(
            inputs: bare || imported ? [path] : [providerPath, path],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        if let provider, !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        func owner(_ name: String) -> SymbolID? {
            sema.symbols.lookupNominal(fqName: ["kotlin", "ranges", name].map(ctx.interner.intern))
        }
        for name in ["IntRange", "LongRange", "CharRange", "ClosedRange", "OpenEndRange"] {
            if bare {
                #expect(owner(name) == nil)
            } else {
                let symbol = try #require(owner(name))
                let interfaceName = name == "ClosedRange" || name == "OpenEndRange"
                let expected: SymbolKind = factory || (interfaceName && !real)
                    ? .function : (interfaceName ? .interface : .class)
                #expect(sema.symbols.symbol(symbol)?.kind == expected)
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        let cases: [(String, RuntimeRangeFactory, String, MemberDispatchReceiverKind)] = [
            ("ints", .intClosed, "IntRange", .intRange),
            ("longs", .longClosed, "LongRange", .longRange),
            ("chars", .charClosed, "CharRange", .charRange),
            ("opens", .intOpen, "IntRange", .intRange),
        ]
        for (function, factoryABI, nominalName, carrierKind) in cases {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body).filter { ctx.interner.resolve($0.callee) == factoryABI.rawValue }
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 2)
            #expect(calls[0].symbol == nil)
            let result = try #require(calls[0].result)
            let actualType = try #require(module.arena.exprType(result))
            if bare || factory {
                if case let .classType(carrier) = sema.types.kind(of: actualType) {
                    #expect(sema.symbols.isRangeCarrier(carrier.classSymbol))
                    #expect(carrier.nullability == .nonNull && carrier.args.isEmpty)
                    #expect(sema.symbols.symbol(carrier.classSymbol)?.fqName ==
                        ["kotlin", "ranges", nominalName].map(ctx.interner.intern))
                    #expect(MemberRuntimeDispatch.rangeReceiverKind(
                        for: actualType, sema: sema, interner: ctx.interner
                    ) == carrierKind)
                } else {
                    Issue.record("Expected a private range carrier for \(function)")
                }
            } else {
                let nominal = try #require(owner(nominalName))
                #expect(sema.types.kind(of: actualType) == .classType(ClassType(
                    classSymbol: nominal, args: [], nullability: .nonNull
                )))
            }
            // Interface registration ABI contract: actual nominal tokens and
            // original range object, never an arbitrary function with that name.
            let interfaces = kirCalls(in: body).filter {
                ctx.interner.resolve($0.callee) == "kk_object_register_itable_iface"
            }
            let methods = kirCalls(in: body).filter {
                ctx.interner.resolve($0.callee) == "kk_object_register_itable_method"
            }
            if real && nominalName == "IntRange" {
                try #require(interfaces.count == 2 && methods.count == 2)
                let expectedIDs = try ["ClosedRange", "OpenEndRange"].map {
                    RuntimeTypeCheckToken.stableNominalTypeID(
                        symbol: try #require(owner($0)), sema: sema, interner: ctx.interner
                    )
                }
                var actualIDs: [Int64] = []
                for registration in interfaces {
                    try #require(registration.arguments.count == 3)
                    #expect(registration.arguments[0] == result)
                    guard case let .intLiteral(value) = module.arena.expr(registration.arguments[1]) else {
                        Issue.record("Expected nominal interface token")
                        continue
                    }
                    actualIDs.append(value)
                }
                #expect(Set(actualIDs) == Set(expectedIDs))
                for registration in methods {
                    try #require(registration.arguments.count == 4)
                    #expect(registration.arguments[0] == result)
                }
            } else {
                #expect(interfaces.isEmpty && methods.isEmpty)
            }
        }
        if factory {
            let selected = try #require(owner("IntRange"))
            let body = try findKIRFunctionBody(named: "ordinary", in: module, interner: ctx.interner)
            let ordinary = try #require(kirCalls(in: body).first { $0.symbol == selected })
            #expect(ordinary.arguments.isEmpty)
            #expect(module.arena.exprType(try #require(ordinary.result)) == sema.types.stringType)
        }
    }
}
