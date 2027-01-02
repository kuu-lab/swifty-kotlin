@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

extension ScopeCallablePropertyPriorityTests {
    @Test(arguments: [true, false])
    func aliasAndWildcardAgainstSamePackageFunction(useAlias: Bool) throws {
        let provider = """
        package provider
        class Holder
        val Holder.aliased: () -> String get() = { "alias" }
        val Holder.pick: () -> String get() = { "wildcard" }
        """
        let imports = useAlias
            ? "import provider.Holder\nimport provider.aliased as pick"
            : "import provider.*"
        let consumer = """
        package consumer
        \(imports)
        fun Holder.pick(): String = "same package"
        fun choose(): String = Holder().pick()
        """

        try withTemporaryFiles(contents: [provider, consumer]) { paths in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false)
            try runToLowering(ctx)
            assertExpectedDiagnostics([], in: ctx)

            let symbols = try #require(ctx.sema?.symbols)
            let alias = try #require(symbols.lookup(fqName: ["provider", "aliased"].map(ctx.interner.intern)))
            let samePackage = try #require(symbols.lookup(fqName: ["consumer", "pick"].map(ctx.interner.intern)))
            let kir = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "choose", in: kir, interner: ctx.interner)
            let calls = body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      symbol == alias || symbol == samePackage else { return nil }
                return symbol
            }
            #expect(calls == [useAlias ? alias : samePackage])
        }
    }

    @Test
    func scopeQueriesRespectTierAndIndexBoundaries() {
        typealias Query = LeanParser.CallableInvocationScopeQuery
        typealias NamedImport = LeanParser.NamedCallableImport
        func check(
            memberExtension: Bool = false, imports: [NamedImport]? = nil,
            samePackage: Bool = false, wildcard: Bool = false,
            priority: Int, trace: [Query], indices: [Int] = []
        ) {
            var visited: [Query] = []
            var positions: [Int] = []
            let result = LeanParser.callableInvocationScopePriority(isLocal: false) { query, index in
                visited.append(query)
                switch query {
                case .hasNominalOwner, .isMemberExtension: return memberExtension ? 1 : 0
                case .importCount: return imports.map { UInt($0.count) + 1 } ?? 0
                case .namedImport:
                    positions.append(index)
                    guard let imports, imports.indices.contains(index) else {
                        Issue.record("Unexpected import index \(index)")
                        return 0
                    }
                    return imports[index].rawValue
                case .isSamePackage: return samePackage ? 1 : 0
                case .hasWildcardImport: return wildcard ? 1 : 0
                }
            }
            #expect(result == priority)
            #expect(visited == trace)
            #expect(positions == indices)
        }

        check(memberExtension: true, priority: 1, trace: [.hasNominalOwner, .isMemberExtension])
        let file: [Query] = [.hasNominalOwner, .importCount]
        check(priority: 0, trace: file)
        check(imports: [.unaliased, .matchingAlias], samePackage: true, wildcard: true,
              priority: 2, trace: file + [.namedImport], indices: [0])
        check(imports: [.differentAlias, .unrelated], samePackage: true, wildcard: true,
              priority: 3, trace: file + [.namedImport, .namedImport, .isSamePackage], indices: [0, 1])
        check(imports: [], wildcard: true, priority: 4, trace: file + [.isSamePackage, .hasWildcardImport])
        check(imports: [.differentAlias], priority: 5,
              trace: file + [.namedImport, .isSamePackage, .hasWildcardImport], indices: [0])
    }

    @Test
    func scopePriorityStopsBeforeUnneededQueries() {
        var queries: [LeanParser.CallableInvocationScopeQuery] = []
        let local = LeanParser.callableInvocationScopePriority(isLocal: true) { query, _ in
            queries.append(query)
            return 0
        }
        #expect(local == 1)
        #expect(queries.isEmpty)

        let member = LeanParser.callableInvocationScopePriority(isLocal: false) { query, _ in
            queries.append(query)
            return query == .hasNominalOwner ? 1 : 0
        }
        #expect(member == 0)
        #expect(queries == [.hasNominalOwner, .isMemberExtension])

        queries.removeAll()
        var importIndices: [Int] = []
        let namedImport = LeanParser.callableInvocationScopePriority(isLocal: false) { query, index in
            queries.append(query)
            switch query {
            case .importCount:
                return 4
            case .namedImport:
                importIndices.append(index)
                return (index == 0 ? LeanParser.NamedCallableImport.differentAlias : .matchingAlias).rawValue
            default:
                return 0
            }
        }
        #expect(namedImport == 2)
        #expect(queries == [.hasNominalOwner, .importCount, .namedImport, .namedImport])
        #expect(importIndices == [0, 1])
    }
}

import CompilerBackend
import Foundation

@Suite
struct ImplicitExtensionSetterTierTests {
    private static let api = """
        package adapters
        class Near(var storage: Int)
        class Outer(var score: Int)
        class Far(var value: Int)
        var Near.score: Int
            get() = storage
            set(value) { storage = value }
        var Far.score: Int
            get() = value
            set(value) { this.value = value }
        var score: Int = 0
        class Same(var score: Int)
        var Same.score: Int
            get() = this.score
            set(value) { this.score = value }
        """
    private static let client = """
        package client
        import adapters.*
        fun <T,R> use(x: T, block: T.() -> R): R = x.block()
        fun Outer.member(n: Near): Int { use(n) { score = 17 }; return score }
        fun Far.extension(n: Near): Int { use(n) { score = 23 }; return value }
        fun global(n: Near): Int { use(n) { score = 31 }; return score }
        fun Same.nominal(): Int { score = 41; return score }
        """

    @Test(arguments: [false, true], ["valid", "val", "private", "rhs"])
    func ordinaryPropertyTierPrecedesSetterAndRHS(imported: Bool, variant: String) throws {
        let api: String
        switch variant {
        case "val":
            api = Self.api.replacingOccurrences(of: "var Near.score", with: "val Near.score")
                .replacingOccurrences(of: "    set(value) { storage = value }\n", with: "")
        case "private":
            api = Self.api.replacingOccurrences(of: "set(value) { storage = value }", with: "private set(value) { storage = value }")
        default: api = Self.api
        }
        var client = Self.client
        if variant == "rhs" {
            for literal in [17, 23, 31] {
                client = client.replacingOccurrences(of: "score = \(literal)", with: "score = \"wrong\"")
            }
        }
        func check(_ ctx: CompilationContext) throws {
            if variant == "valid" { try runToKIR(ctx) } else { try runSema(ctx) }
            let sema = try #require(ctx.sema)
            let near = try #require(sema.symbols.lookup(fqName: ["adapters", "Near"].map(ctx.interner.intern)))
            let properties = sema.symbols.lookupAll(fqName: ["adapters", "score"].map(ctx.interner.intern))
            let property = try #require(properties.first { id in
                guard let type = sema.symbols.extensionPropertyReceiverType(for: id),
                      case let .classType(receiver) = sema.types.kind(of: type)
                else { return false }
                return receiver.classSymbol == near
            })
            if variant != "valid" {
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 3, "\(variant): \(errors)")
                if variant == "val" { #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0014" }) }
                if variant == "private" { #expect(errors.allSatisfy { $0.message.contains("private") }) }
                let fartherSetters = Set(properties.filter { $0 != property }.compactMap {
                    sema.symbols.extensionPropertySetterAccessor(for: $0)
                })
                #expect(!sema.bindings.callBindings.values.contains { fartherSetters.contains($0.chosenCallee) })
                return
            }
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            // Same-tier nominal property wins over the same-name extension.
            // Check this before the intentionally failing nearer-tier assertions
            // so the parent independently proves the existing nominal path.
            let same = try #require(sema.symbols.lookup(fqName: ["adapters", "Same"].map(ctx.interner.intern)))
            let nominalProperty = try #require(sema.symbols.lookup(fqName: ["adapters", "Same", "score"].map(ctx.interner.intern)))
            #expect(sema.symbols.parentSymbol(for: nominalProperty) == same)
            let ast = try #require(ctx.ast)
            let nominalAssignments = sema.bindings.identifierSymbols.filter { id, _ in
                guard case let .localAssign(_, value, _) = ast.arena.expr(id),
                      case .intLiteral(41, _) = ast.arena.expr(value) else { return false }
                return true
            }
            #expect(nominalAssignments.count == 1)
            #expect(nominalAssignments.values.first == nominalProperty)
            let kir = try #require(ctx.kir)
            let nominalFunction = try #require(findAllKIRFunctions(in: kir).first {
                ctx.interner.resolve($0.name) == "nominal"
            })
            let nominalReceiver = try #require(nominalFunction.params.first)
            if case let .classType(receiver) = sema.types.kind(of: nominalReceiver.type) {
                #expect(receiver.classSymbol == same)
            } else { Issue.record("Nominal receiver must be Same") }
            let offset = sema.symbols.nominalLayout(for: same)?.fieldOffsets[
                sema.symbols.backingFieldSymbol(for: nominalProperty) ?? nominalProperty
            ]
            let nominalSetter = sema.symbols.extensionPropertySetterAccessor(for: nominalProperty)
            let writes = nominalFunction.body.filter {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0,
                      args.count >= 2,
                      kir.arena.expr(args[0]) == .symbolRef(nominalReceiver.symbol),
                      kir.arena.expr(args.last!) == .intLiteral(41)
                else { return false }
                if args.count == 2 { return nominalSetter != nil && symbol == nominalSetter }
                guard args.count == 3, let offset else { return false }
                return kir.arena.expr(args[1]) == .intLiteral(Int64(offset))
            }
            #expect(writes.count == 1, "Nominal setter must write the actual Same receiver and RHS")

            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
            let receiverType = try #require(sema.symbols.extensionPropertyReceiverType(for: property))
            let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == setter }
            #expect(bindings.count == 3)
            #expect(bindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
            #expect(bindings.keys.allSatisfy {
                sema.bindings.identifierSymbol(for: $0) == property
                    && sema.bindings.implicitReceiverMemberReceiverType(for: $0) == receiverType
            })
            var values: Set<Int64> = []
            for function in findAllKIRFunctions(in: kir) {
                for instruction in function.body {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                          symbol == setter else { continue }
                    try #require(args.count == 2)
                    #expect(kir.arena.exprType(args[0]) == receiverType)
                    if case let .intLiteral(value) = kir.arena.expr(args[1]) { values.insert(value) }
                }
            }
            #expect(values == [17, 23, 31])
        }

        if !imported {
            try withTemporaryFiles(contents: [api, client]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("SetterTier.kklib")
        try withTemporaryFile(contents: api) { input in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: "SetterTier", inputs: [input], outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: client) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }
}
