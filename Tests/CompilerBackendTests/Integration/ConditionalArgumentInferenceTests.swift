@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private func ordinaryCalls(_ ctx: CompilationContext, path: String, free: Bool) throws -> [(id: ExprID, args: [CallArgument])] {
    let ast = try #require(ctx.ast)
    return ast.arena.exprs.enumerated().compactMap { index, expression in
        let id = ExprID(rawValue: Int32(index))
        guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { return nil }
        switch expression {
        case let .memberCall(_, name, _, args, _) where !free && ctx.interner.resolve(name) == "fold":
            return (id, args)
        case let .call(callee, _, args, _) where free:
            if case let .nameRef(name, _) = ast.arena.expr(callee), ctx.interner.resolve(name) == "compose" {
                return (id, args)
            }
            return nil
        default:
            return nil
        }
    }.sorted { ast.arena.exprRange($0.id)!.start.offset < ast.arena.exprRange($1.id)!.start.offset }
}

@Suite
struct ConditionalFunctionArgumentInferenceTests {
    @Test(arguments: ["extensionSource", "extensionArtifact", "memberSource", "memberArtifact",
                      "freeSource", "freeArtifact"])
    func mixedConditionalUsesOrdinarySiblingConstraint(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let free = mode.hasPrefix("free")
        let member = mode.hasPrefix("member")
        let provider = if free {
            """
            package provider
            class Bag<T>
            fun <T,R> compose(b:Bag<T>,initial:R,operation:(R,T)->R):R=initial
            """
        } else if member {
            """
            package provider
            class Bag<T> { fun <R> fold(initial:R,operation:(R,T)->R):R=initial }
            """
        } else {
            """
            package provider
            class Bag<T>
            fun <T,R> Bag<T>.fold(initial:R,operation:(R,T)->R):R=initial
            """
        }
        let ordinary = free ? "compose(b," : "b.fold("
        let explicit = free ? "compose<Long,String>(b," : member ? "b.fold<String>(" : "b.fold<Long,String>("
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ConditionalFunctionOwners.kklib")
        let providerPath = "/virtual/conditional-function-owner.kt"
        let path = "/virtual/conditional-function-client.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "ConditionalFunctionOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ body: String) -> CompilationContext {
            let source = "package client\nimport provider.Bag\n"
                + (free ? "import provider.compose\n" : member ? "" : "import provider.fold\n") + body
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let valid = context("""
            var hits:Int=0
            fun gate(flag:Boolean):Boolean { hits += 1; return flag }
            fun mix(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun reverse(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) {a,b->a} else op)
            fun named(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)operation=if(flag) op else {a,b->a},initial="a")
            fun effectful(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(gate(flag)) op else {a,b->a})
            fun typedBoth(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a:String,b:Long->a})
            fun typedLocal(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any { val chosen:(String,Long)->String=if(flag) op else {a,b->a}; return \(ordinary)"a",chosen) }
            fun explicit(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(explicit)"a",if(flag) op else {a,b->a})
            fun bothValues(b:Bag<Long>,flag:Boolean,a:(String,Long)->String,c:(String,Long)->String):Any=\(ordinary)"a",if(flag) a else c)
            """)
        try CompilerTestSupport.runToKIR(valid)
        try #require(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
        let sema = try #require(valid.sema)
        let ast = try #require(valid.ast)
        let types = sema.types
        let expectedOwner = free ? ["provider", "compose"] : member ? ["provider", "Bag", "fold"] : ["provider", "fold"]
        let owner = try #require(sema.symbols.lookup(fqName: expectedOwner.map(valid.interner.intern)))
        let symbol = try #require(sema.symbols.symbol(owner))
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        #expect(symbol.flags.contains(.importedLibrary) == imported)
        let expectedCallback = types.make(.functionType(FunctionType(
            params: [types.stringType, types.longType], returnType: types.stringType
        )))
        let calls = try ordinaryCalls(valid, path: path, free: free)
        try #require(calls.count == 8)
        var conditionalCount = 0
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call.id))
            #expect(binding.chosenCallee == owner)
            #expect(binding.substitutedTypeArguments == [types.longType, types.stringType])
            #expect(sema.bindings.exprType(for: call.id) == types.stringType)
            let expectedMapping: [Int: Int] = if index == 2 {
                free ? [0: 0, 1: 2, 2: 1] : [0: 1, 1: 0]
            } else {
                free ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]
            }
            #expect(binding.parameterMapping == expectedMapping)
            for argument in call.args {
                guard case let .ifExpr(condition, thenExpr, elseExpr?, _) = ast.arena.expr(argument.expr) else { continue }
                #expect(sema.bindings.exprType(for: condition) == types.booleanType)
                #expect(sema.bindings.exprType(for: argument.expr) == expectedCallback)
                #expect(sema.bindings.exprType(for: thenExpr) == expectedCallback)
                #expect(sema.bindings.exprType(for: elseExpr) == expectedCallback)
                conditionalCount += 1
            }
        }
        #expect(conditionalCount == 7)
        let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(valid.interner.intern)))
        let body = try findKIRFunctionBody(named: "effectful", in: try #require(valid.kir), interner: valid.interner)
        #expect(body.filter {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == gate
        }.count == 1)

        let invalid = context("""
            fun wrongValue(b:Bag<Long>,flag:Boolean,op:(String,String)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun wrongArity(b:Bag<Long>,flag:Boolean,op:(String)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun wrongResult(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->1})
            fun wrongCondition(b:Bag<Long>,flag:Int,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badCalls = try ordinaryCalls(invalid, path: path, free: free)
        try #require(badCalls.count == 4)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        let expectedCodes = ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0473",
                             "KSWIFTK-TYPE-0001", "KSWIFTK-TYPE-0001"]
        for (index, call) in badCalls.enumerated() {
            let range = try #require(badAST.arena.exprRange(call.id))
            #expect(errors.filter { $0.primaryRange == range }.map(\.code) == [expectedCodes[index]])
            #expect(badSema.bindings.callBinding(for: call.id) == nil)
            #expect(badSema.bindings.exprType(for: call.id) == badSema.types.errorType)
        }
        // Existing receiverless/member paths additionally diagnose the
        // condition itself. Preserve that exact distinct baseline; extension
        // recovery already reports only its enclosing-call failure.
        let conditionErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0467" }
        #expect(conditionErrors.count == (free || member ? 1 : 0))
        if let error = conditionErrors.first,
           let conditional = badCalls.last?.args.first(where: {
               if case .ifExpr = badAST.arena.expr($0.expr) { return true }
               return false
           }),
           case let .ifExpr(condition, _, _, _) = badAST.arena.expr(conditional.expr) {
            #expect(error.primaryRange == badAST.arena.exprRange(condition))
        }
        #expect(errors.count == expectedCodes.count + conditionErrors.count)
    }

    @Test
    func importedGenericQualifiedCallsFreezeOnlyWithCompiledBodyEvidence() throws {
        try importedQualifiedCallsFreezeOnlyWithCompiledBodyEvidence(generic: true)
    }

    @Test
    func importedNongenericQualifiedCallsFreezeOnlyWithCompiledBodyEvidence() throws {
        try importedQualifiedCallsFreezeOnlyWithCompiledBodyEvidence(generic: false)
    }

    private func importedQualifiedCallsFreezeOnlyWithCompiledBodyEvidence(generic: Bool) throws {
        let genericProducer = """
        package floatingprovider
        fun <T> pick(a: T, b: T): T = a
        fun <T> combine(a: Int, b: Int, marker: T): Int = a * 10 + b
        fun <T> defaulted(a: Int, b: Int, marker: T, c: Int = 3): Int = a * 100 + b * 10 + c
        inline fun <T> inlinePick(a: T, b: T): T = a
        inline fun <reified T> reifiedPick(a: T, b: T): T = a
        fun <T> varargPick(vararg values: T): Int = 1
        fun <T> T.extensionPick(b: T): T = this
        fun nongeneric(a: Int, b: Int): Int = a
        fun varargInt(vararg values: Int): Int = 1
        fun Int.extensionInt(b: Int): Int = this
        class Holder {
            fun <T> memberPick(a: T, b: T): T = a
            fun memberInt(a: Int, b: Int): Int = a
        }
        interface Contract {
            fun <T> required(a: T, b: T): T
            fun requiredInt(a: Int, b: Int): Int
        }
        """
        let producer = generic ? genericProducer : genericProducer
            .replacingOccurrences(of: "fun <T> pick(a: T, b: T): T", with: "fun pick(a: Int, b: Int): Int")
            .replacingOccurrences(of: "fun <T> combine(a: Int, b: Int, marker: T)", with: "fun combine(a: Int, b: Int, marker: String)")
            .replacingOccurrences(of: "fun <T> defaulted(a: Int, b: Int, marker: T,", with: "fun defaulted(a: Int, b: Int, marker: String,")
        let genericConsumer = """
        package floatingconsumer
        import floatingprovider.*
        fun selected(): Int { var x = 1; return floatingprovider.pick<Int>(x, if (true) { x = 2; x } else 0) }
        fun ordinary(): Int { var x = 1; return pick<Int>(x, if (true) { x = 2; x } else 0) }
        fun selectedConcrete(): Int { var x = 1; return floatingprovider.combine<String>(x, if (true) { x = 2; x } else 0, "marker") }
        fun selectedNamed(): Int { var x = 1; return floatingprovider.combine<String>(b = x, a = if (true) { x = 2; x } else 0, marker = "marker") }
        fun selectedDefault(): Int { var x = 1; return floatingprovider.defaulted<String>(x, if (true) { x = 2; x } else 0, "marker") }
        fun stable(): Int { var x = 1; return floatingprovider.pick<Int>(x, 2) }
        """
        let consumer = generic ? genericConsumer : genericConsumer
            .replacingOccurrences(of: "pick<Int>", with: "pick")
            .replacingOccurrences(of: "combine<String>", with: "combine")
            .replacingOccurrences(of: "defaulted<String>", with: "defaulted")
        try withCompiledLibrary(source: producer, moduleName: "GenericFQNProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false) { library in
            let artifact = URL(fileURLWithPath: library, isDirectory: true)
            let decoder = MetadataDecoder(), encoder = MetadataEncoder()
            let records = decoder.decode(try Data(contentsOf: artifact.appendingPathComponent("metadata.bin")))
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let legacy = directory.appendingPathComponent("GenericFQNProvider.kklib")
            try FileManager.default.copyItem(at: artifact, to: legacy)
            let oldRecords = decoder.decode(encoder.serialize(records)
                .replacingOccurrences(of: " callableBodyOrigin=compiledSource", with: ""))
            #expect(oldRecords.count == records.count)
            try encoder.serializeCompactIndexed(oldRecords)
                .write(to: legacy.appendingPathComponent("metadata.bin"), options: .atomic)
            try withTemporaryFile(contents: consumer) { input in
                for (provider, current) in [(library, true), (legacy.path, false)] {
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [provider],
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    if current { try CompilerTestSupport.runToKIR(ctx) }
                    else { try CompilerTestSupport.runSema(ctx) }
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    let sema = try #require(ctx.sema)
                    let interner = ctx.interner
                    func symbol(_ path: String) throws -> SymbolID {
                        let name = ("floatingprovider." + path).split(separator: ".").map { interner.intern(String($0)) }
                        return try #require(sema.symbols.lookupAll(fqName: name).first {
                            sema.symbols.symbol($0)?.kind == .function
                        })
                    }
                    let pick = try symbol("pick"), combine = try symbol("combine"), defaulted = try symbol("defaulted")
                    let nongeneric = try symbol("nongeneric")
                    for (id, name) in [(pick, "pick"), (combine, "combine"), (defaulted, "defaulted"), (nongeneric, "nongeneric")] {
                        #expect(sema.symbols.importedProjectProvider(for: id) != nil)
                        #expect(sema.symbols.importedKotlinCallableBodyOrigin(for: id) == (current ? .compiledSource : .unknown))
                        #expect(sema.symbols.isOrdinaryImportedTopLevelFunction(id, named: interner.intern(name)) == current)
                        #expect(!sema.symbols.isUnlinkedOrdinaryTopLevelSourceFunction(id, named: interner.intern(name)))
                    }
                    for name in ["inlinePick", "reifiedPick", "varargPick", "extensionPick",
                                 "Holder.memberPick", "Contract.required", "varargInt",
                                 "extensionInt", "Holder.memberInt", "Contract.requiredInt"] {
                        let id = try symbol(name)
                        #expect(sema.symbols.importedProjectProvider(for: id) != nil)
                        let short = String(name.split(separator: ".").last!)
                        #expect(!sema.symbols.isOrdinaryImportedTopLevelFunction(id, named: interner.intern(short)))
                    }
                    // Legacy unknown is only an applicability negative; do not
                    // assert the previous incorrect runtime result.
                    guard current else { continue }
                    let module = try #require(ctx.kir)
                    let qualified = sema.bindings.callBindings.filter { sema.bindings.isFQNTopLevelCallExpr($0.key) }.map(\.value)
                    #expect(qualified.contains { $0.chosenCallee == pick && $0.substitutedTypeArguments == (generic ? [sema.types.intType] : []) })
                    #expect(qualified.contains { $0.chosenCallee == combine && $0.parameterMapping == [0: 1, 1: 0, 2: 2] })
                    #expect(qualified.contains { $0.chosenCallee == defaulted && $0.parameterMapping == [0: 0, 1: 1, 2: 2] })
                    for (name, target, operand) in [
                        ("selected", pick, 0), ("ordinary", pick, 0), ("selectedConcrete", combine, 0),
                        ("selectedNamed", combine, 1), ("selectedDefault", defaulted, 0)
                    ] {
                        let function = try findKIRFunction(named: name, in: module, interner: interner)
                        let body = function.body
                        let local = try #require(body.compactMap { instruction -> KIRExprID? in
                            if case let .constValue(result, .intLiteral(1)) = instruction { return result }
                            return nil
                        }.first)
                        let call = try #require(kirCalls(in: body).first {
                            name == "selectedDefault" ? $0.callee == interner.intern("defaulted$default") : $0.symbol == target
                        })
                        try #require(call.arguments.indices.contains(operand))
                        let snapshot = call.arguments[operand]
                        #expect(snapshot != local)
                        #expect(module.arena.exprType(snapshot) == sema.types.intType)
                        let read = try #require(body.firstIndex { $0 == .copy(from: local, to: snapshot) })
                        let overwrite = try #require(body.firstIndex {
                            if case let .copy(_, to) = $0 { return to == local }
                            return false
                        })
                        #expect(read < overwrite)
                        #expect(overwrite < call.index)
                        #expect(function.instructionLocations.count == body.count)
                        if name == "selectedDefault" {
                            try #require(call.arguments.count == 5)
                            #expect(module.arena.expr(call.arguments[4]) == .intLiteral(8))
                        }
                    }
                    let stable = try findKIRFunctionBody(named: "stable", in: module, interner: interner)
                    let local = try #require(stable.compactMap { instruction -> KIRExprID? in
                        if case let .constValue(result, .intLiteral(1)) = instruction { return result }
                        return nil
                    }.first)
                    #expect(kirCalls(in: stable).first { $0.symbol == pick }?.arguments.first == local)
                }
            }
        }
    }
}

@Suite
struct ConditionalIntegerArgumentInferenceTests {
    @Test(arguments: ["extensionSource", "extensionArtifact", "memberSource", "memberArtifact",
                      "freeSource", "freeArtifact"])
    func literalConditionalUsesOrdinarySiblingConstraint(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let free = mode.hasPrefix("free")
        let member = mode.hasPrefix("member")
        let provider = if free {
            """
            package provider
            class Bag<T>
            fun <T,R> compose(b:Bag<T>,initial:R,operation:(R,T)->R):R=initial
            """
        } else if member {
            """
            package provider
            class Bag<T> { fun <R> fold(initial:R,operation:(R,T)->R):R=initial }
            """
        } else {
            """
            package provider
            class Bag<T>
            fun <T,R> Bag<T>.fold(initial:R,operation:(R,T)->R):R=initial
            """
        }
        let ordinary = free ? "compose(b," : "b.fold("
        let explicit = free ? "compose<Long,Long>(b," : member ? "b.fold<Long>(" : "b.fold<Long,Long>("
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ConditionalOwners.kklib")
        let providerPath = "/virtual/conditional-integer-owner.kt"
        let path = "/virtual/conditional-integer-client.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "ConditionalOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ body: String) -> CompilationContext {
            let source = "package client\nimport provider.Bag\n"
                + (free ? "import provider.compose\n" : member ? "" : "import provider.fold\n") + body
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let valid = context("""
            var hits:Int=0
            fun gate(flag:Boolean):Boolean { hits += 1; return flag }
            fun conditionalLong(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(flag) 0 else 1,op)
            fun conditionalByte(b:Bag<Long>,flag:Boolean,op:(Byte,Long)->Byte):Any=\(ordinary)if(flag) -1 else 127,op)
            fun named(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)operation=op,initial=if(flag) 0 else 1)
            fun effectful(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(gate(flag)) 0 else 1,op)
            fun literal(b:Bag<Long>,op:(Long,Long)->Long):Any=\(ordinary)0,op)
            fun mixedLiteral(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(flag) 0 else 1L,op)
            fun explicit(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Long=\(explicit)if(flag) 0 else 1,op)
            fun local(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Long {
                val n:Long=if(flag) 0 else 1
                return \(ordinary)n,op)
            }
            fun computed(b:Bag<Long>,op:(Long,Long)->Long):Any=\(ordinary)1+2,op)
            fun select(n:Int):String="int"
            fun select(n:Long):Long=n
            fun defaultChoice(flag:Boolean):String=select(if(flag) 0 else 1)
            fun <T> identity(v:T):T=v
            fun defaultGeneric(flag:Boolean):Any=identity(if(flag) 0 else 1)
            """)
        try CompilerTestSupport.runToKIR(valid)
        try #require(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
        let sema = try #require(valid.sema)
        let ast = try #require(valid.ast)
        let types = sema.types
        let expectedOwner = free ? ["provider", "compose"] : member ? ["provider", "Bag", "fold"] : ["provider", "fold"]
        let owner = try #require(sema.symbols.lookup(fqName: expectedOwner.map(valid.interner.intern)))
        let symbol = try #require(sema.symbols.symbol(owner))
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        #expect(symbol.flags.contains(.importedLibrary) == imported)
        let expectedReturns = [types.longType, types.byteType, types.longType, types.longType,
                               types.longType, types.longType, types.longType, types.longType, types.longType]
        let calls = try ordinaryCalls(valid, path: path, free: free)
        try #require(calls.count == expectedReturns.count)
        var conditionalCount = 0
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call.id))
            let expected = expectedReturns[index]
            #expect(binding.chosenCallee == owner)
            #expect(binding.substitutedTypeArguments == [types.longType, expected])
            #expect(sema.bindings.exprType(for: call.id) == expected)
            let expectedMapping: [Int: Int] = if index == 2 {
                free ? [0: 0, 1: 2, 2: 1] : [0: 1, 1: 0]
            } else {
                free ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]
            }
            #expect(binding.parameterMapping == expectedMapping)
            for argument in call.args {
                guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(argument.expr) else { continue }
                #expect(sema.bindings.exprType(for: argument.expr) == expected)
                #expect(sema.bindings.exprType(for: thenExpr) == expected)
                #expect(sema.bindings.exprType(for: elseExpr) == expected)
                conditionalCount += 1
            }
        }
        #expect(conditionalCount == 6)
        let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(valid.interner.intern)))
        let body = try findKIRFunctionBody(named: "effectful", in: try #require(valid.kir), interner: valid.interner)
        #expect(body.filter {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == gate
        }.count == 1)

        var defaultCalls = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id), valid.sourceManager.path(of: range.start.file) == path,
                  let selected = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            switch valid.interner.resolve(selected.name) {
            case "select":
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [types.intType])
                #expect(sema.bindings.exprType(for: id) == types.stringType)
                defaultCalls += 1
            case "identity":
                #expect(binding.substitutedTypeArguments == [types.intType])
                #expect(sema.bindings.exprType(for: id) == types.intType)
                defaultCalls += 1
            default:
                break
            }
        }
        #expect(defaultCalls == 2)

        let invalid = context("""
            fun variable(b:Bag<Long>,flag:Boolean,n:Int,op:(Long,Long)->Long):Any=\(ordinary)if(flag) n else 1,op)
            fun overflow(b:Bag<Long>,flag:Boolean,op:(Byte,Long)->Byte):Any=\(ordinary)if(flag) 128 else 0,op)
            """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badCalls = try ordinaryCalls(invalid, path: path, free: free)
        #expect(badCalls.count == 2)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-TYPE-0001", "KSWIFTK-TYPE-0001"])
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(badCalls.compactMap { badAST.arena.exprRange($0.id) }))
        for call in badCalls {
            #expect(badSema.bindings.callBinding(for: call.id) == nil)
            #expect(badSema.bindings.exprType(for: call.id) == badSema.types.errorType)
        }
    }
}
