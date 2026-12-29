@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JavaAtomicReferenceCoreSourceTests {
    enum Mode: String, CaseIterable, Sendable {
        case bare
        case source
        case artifact
        // A legally generated current-compiler artifact with the old
        // declaration representation, not a historical source-hash bypass.
        case legacyArtifact

        var imported: Bool { self == .artifact || self == .legacyArtifact }
        var sourceOwned: Bool { self == .source || self == .artifact }
    }

    private let ownerName = "java.util.concurrent.atomic.AtomicReference"

    private let memberContracts: [(name: String, labels: [String], link: String, returnsValue: Bool)] = [
        ("<init>", ["size"], "kk_atomic_ref_create", false),
        ("load", [], "__kk_atomic_ref_load", true),
        ("store", ["value"], "__kk_atomic_ref_store", false),
        ("exchange", ["new"], "__kk_atomic_ref_exchange", true),
        ("get", [], "__kk_atomic_ref_load", true),
        ("set", ["value"], "__kk_atomic_ref_store", false),
        ("getAndSet", ["newValue"], "__kk_atomic_ref_exchange", true),
        ("compareAndExchange", ["expect", "update"], "__kk_atomic_ref_compareAndExchange", true),
    ]

    private func addFixture(to ctx: CompilationContext, sourceOwned: Bool, includeConsole: Bool = false) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotations = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        if sourceOwned {
            let source = try #require(sources.first { $0.path.hasSuffix("java/util/concurrent/atomic/AtomicReference.kt") })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        if includeConsole {
            // Use only the genuine bundled String output surface for the
            // no-stdlib executable probe, not unrelated Console/IOException
            // APIs or an assumed synthetic Boolean println implementation.
            let console = try #require(sources.first { $0.path == "__bundled_kotlin/io/Console.kt" })
            let text = try #require(String(data: console.contents, encoding: .utf8))
            let rawDeclaration = """
                @PublishedApi
                @KsSymbolName("__kk_println_raw")
                internal external fun __printlnStringRaw(message: String)
                """
            let printDeclaration = """
                public fun println(message: String) {
                    __printlnStringRaw(message)
                }
                """
            try #require(text.contains(rawDeclaration))
            try #require(text.contains(printDeclaration))
            _ = ctx.sourceManager.addFile(path: console.path, contents: Data(
                ("package kotlin.io\nimport kotlin.internal.KsSymbolName\n" + rawDeclaration + "\n" + printDeclaration).utf8), origin: .bundledStdlib)
            // The callback exception probe needs only the genuine Throwable
            // constructor; the stack-trace API would add unrelated stdlib
            // dependencies to this otherwise isolated fixture.
            let throwable = try #require(sources.first { $0.path == "__bundled_kotlin/Throwable.kt" })
            let throwableText = try #require(String(data: throwable.contents, encoding: .utf8))
            let throwableHeader = "public open class Throwable {"
            let throwableConstructor = """
                    @KsSymbolName("__kk_throwable_new")
                    public constructor(message: String?)
                """
            try #require(throwableText.contains(throwableHeader))
            try #require(throwableText.contains(throwableConstructor))
            _ = ctx.sourceManager.addFile(path: throwable.path, contents: Data(
                ("package kotlin\nimport kotlin.internal.KsSymbolName\n" + throwableHeader + "\n" + throwableConstructor + "\n}").utf8), origin: .bundledStdlib)
        }
    }

    private func context(
        mode: Mode, usage: String, emit: EmitMode, in directory: URL,
        legacyReferenceExtensions: String? = nil, fixtureExtensions: String? = nil
    ) throws -> CompilationContext {
        let library = directory.appendingPathComponent("JavaAtomicReferenceCore.kklib")
        if mode.imported {
            let producer = makeCompilationContext(
                inputs: [], moduleName: "JavaAtomicReferenceCore", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true
            )
            try addFixture(to: producer, sourceOwned: mode.sourceOwned, includeConsole: emit == .executable)
            if let fixtureExtensions {
                _ = producer.sourceManager.addFile(path: "__bundled_java/util/concurrent/atomic/FixtureExtensions.kt", contents: Data(fixtureExtensions.utf8), origin: .bundledStdlib)
            }
            if mode == .legacyArtifact, let legacyReferenceExtensions {
                _ = producer.sourceManager.addFile(path: "__bundled_java/util/concurrent/atomic/LegacyReferenceExtensions.kt", contents: Data(legacyReferenceExtensions.utf8), origin: .bundledStdlib)
            }
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            if mode.sourceOwned {
                let sema = try #require(producer.sema)
                let owner = try #require(producer.symbol(ownerName))
                let property = try #require(producer.symbol(ownerName + ".value"))
                #expect(sema.symbols.propertyHasCustomGetter(for: property))
                #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
                #expect(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[property] == nil, "Producer layout must not allocate a computed value slot")
            }
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            let metadataPath = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadataPath)))
            let ownerRecord = try #require(records.first { $0.fqName == ownerName && $0.kind == .class })
            let valueRecord = try #require(records.first { $0.fqName == ownerName + ".value" && $0.kind == .property })
            // Both representations must be real exported declaration
            // records, rather than only a consumer-synthesized nominal.
            for contract in memberContracts {
                let members = records.filter {
                    $0.fqName == ownerName + "." + contract.name
                        && ($0.externalLinkName ?? $0.mangledName) == contract.link
                }
                // This explicit old-representation fixture authors get as
                // a package extension; the legacy producer consequently
                // omits the synthetic nominal get row. Keep the existing
                // core contract for every other row and fixture.
                let expected = fixtureExtensions != nil && !mode.sourceOwned && contract.name == "get" ? 0 : 1
                #expect(members.count == expected, "Missing or duplicate producer record: \(contract.name), mode \(mode)")
            }
            if legacyReferenceExtensions != nil {
                let package = ownerName.split(separator: ".").dropLast().joined(separator: ".")
                for name in ["compareAndSet", "weakCompareAndSet", "lazySet", "getAndUpdate",
                             "updateAndGet", "getAndAccumulate", "accumulateAndGet"] {
                    let members = records.filter { $0.fqName == ownerName + "." + name && $0.kind == .function }
                    let aliases = records.filter { $0.fqName == package + "." + name && $0.kind == .function }
                    #expect(members.count == (mode.sourceOwned ? 1 : 0), "Producer ordinary member: \(name)")
                    #expect(aliases.count == 1, "Producer compatibility alias: \(name)")
                }
            }
            if fixtureExtensions != nil {
                let aliases = records.filter { $0.fqName == "java.util.concurrent.atomic.get" && $0.kind == .function }
                #expect(aliases.count == 2, "Both fixture extensions must be exported by the actual producer")
            }
            if mode.sourceOwned {
                #expect(valueRecord.propertyGetterExternalLinkName?.isEmpty == false)
                #expect(valueRecord.propertySetterExternalLinkName?.isEmpty == false)
                #expect(ownerRecord.fieldOffsets?.contains(ownerName + ".value@") != true, "Producer metadata must not encode a computed value field")
            }
        }
        let path = "/virtual/java-atomic-reference-core.kt"
        let ctx = makeCompilationContext(
            inputs: [path], emit: emit, outputPath: directory.appendingPathComponent("consumer").path,
            includeStdlib: false, stdlibLibraryPath: mode.imported ? library.path : nil
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        if mode == .source {
            try addFixture(to: ctx, sourceOwned: true, includeConsole: emit == .executable)
            if let fixtureExtensions {
                _ = ctx.sourceManager.addFile(path: "__bundled_java/util/concurrent/atomic/FixtureExtensions.kt", contents: Data(fixtureExtensions.utf8), origin: .bundledStdlib)
            }
        }
        return ctx
    }

    @Test(arguments: Mode.allCases, [false, true])
    func coreMembersKeepFlexibleSignaturesAndOrdinaryOwnership(mode: Mode, nullableArgument: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let typeArgument = nullableArgument ? "Any?" : "Any"
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            fun probe() {
                val ref: AtomicReference<\(typeArgument)> = AtomicReference<\(typeArgument)>(\(nullableArgument ? "null" : "size = null"))
                ref.store(\(nullableArgument ? "null" : "value = null"))
                ref.set(\(nullableArgument ? "null" : "value = null"))
                val load: Any? = ref.load()
                val get: Any? = ref.get()
                val exchange: Any? = ref.exchange(\(nullableArgument ? "null" : "new = null"))
                val getAndSet: Any? = ref.getAndSet(\(nullableArgument ? "null" : "newValue = null"))
                val compare: Any? = ref.compareAndExchange(\(nullableArgument ? "null, null" : "expect = null, update = null"))
                ref.value = null
                val property: Any? = ref.value
            }
            """
        let ctx = try context(mode: mode, usage: usage, emit: .kirDump, in: directory)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let types = sema.types
        let ast = try #require(ctx.ast)
        let ownerFQName = ownerName.split(separator: ".").map { ctx.interner.intern(String($0)) }
        let owners = sema.symbols.lookupAll(fqName: ownerFQName).filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1, "The authored/imported declaration must not coexist with a second nominal owner")
        let owner = try #require(owners.first)
        if mode == .source {
            // Bundled nominal placeholders may retain a nil declSite after
            // being claimed. Prove that the actual authored class declaration
            // owns this exact symbol, not only that a synthetic name exists.
            let file = try #require(ast.sortedFiles.first {
                ctx.sourceManager.path(of: $0.fileID).hasSuffix("/atomic/AtomicReference.kt")
            })
            #expect(ctx.sourceManager.origin(of: file.fileID) == .bundledStdlib)
            let declaration = try #require(file.topLevelDecls.first { id in
                guard case let .classDecl(info) = ast.arena.decl(id) else { return false }
                return ctx.interner.resolve(info.name) == "AtomicReference"
            })
            #expect(sema.bindings.declSymbols[declaration] == owner)
            #expect(sema.symbols.sourceFileID(for: owner) == file.fileID)
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == false)
        } else if mode.imported {
            #expect(sema.symbols.isImportedStdlibSymbol(owner))
        }
        let parameter = try #require(types.nominalTypeParameterSymbols(for: owner).first)
        #expect(types.nominalTypeParameterSymbols(for: owner) == [parameter])

        func expectPlatformParameter(_ type: TypeID) {
            guard case let .typeParam(typeParameter) = types.kind(of: type) else {
                Issue.record("Expected a flexible occurrence of the nominal AtomicReference<T> parameter")
                return
            }
            #expect(typeParameter.symbol == parameter)
            #expect(typeParameter.nullability == .platformType)
            #expect(typeParameter.capture == nil)
        }

        for contract in memberContracts {
            let name = ctx.interner.intern(contract.name)
            let memberIDs = sema.symbols.lookupAll(fqName: ownerFQName + [name]).filter {
                sema.symbols.symbol($0)?.kind == (contract.name == "<init>" ? .constructor : .function)
            }
            try #require(memberIDs.count == 1, "Duplicate \(contract.name) registration")
            let member = try #require(memberIDs.first)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            let declaration = try #require(sema.symbols.symbol(member))
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.externalLinkName(for: member) == contract.link)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == contract.labels)
            #expect(signature.parameterTypes.count == contract.labels.count)
            #expect(!signature.canThrow)
            signature.parameterTypes.forEach(expectPlatformParameter)
            if contract.returnsValue { expectPlatformParameter(signature.returnType) }
            if ["store", "set"].contains(contract.name) { #expect(signature.returnType == types.unitType) }

            if mode == .source {
                let range = try #require(declaration.declSite)
                #expect(ctx.sourceManager.origin(of: range.start.file) == .bundledStdlib)
                #expect(ctx.sourceManager.path(of: range.start.file).hasSuffix("/atomic/AtomicReference.kt"))
            } else if mode.imported {
                #expect(sema.symbols.isImportedStdlibSymbol(member))
            }
            if contract.name == "<init>" {
                let bindings = sema.bindings.callBindings.filter { expr, binding in
                    isUserSourceExpr(expr, in: ctx) && binding.chosenCallee == member
                }
                try #require(bindings.count == 1)
                let expected = nullableArgument ? types.makeNullable(types.anyType) : types.anyType
                #expect(bindings.first?.value.substitutedTypeArguments == [expected])
            } else {
                let calls = memberCallExprIDs(named: contract.name, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                try #require(calls.count == 1)
                #expect(sema.bindings.callBinding(for: try #require(calls.first))?.chosenCallee == member)
            }
        }
        let properties = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("value")])
            .filter { sema.symbols.symbol($0)?.kind == .property }
        try #require(properties.count == 1)
        let property = try #require(properties.first)
        let propertyInfo = try #require(sema.symbols.symbol(property))
        #expect(propertyInfo.flags.contains(.mutable))
        expectPlatformParameter(try #require(sema.symbols.propertyType(for: property)))
        if mode.sourceOwned {
            #expect(sema.symbols.propertyHasCustomGetter(for: property))
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
            let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
            #expect(!kirCalls(to: getter, in: body).isEmpty)
            #expect(!kirCalls(to: setter, in: body).isEmpty)
            if mode == .artifact {
                #expect(sema.symbols.externalLinkName(for: getter)?.isEmpty == false)
                #expect(sema.symbols.externalLinkName(for: setter)?.isEmpty == false)
            }
            #expect(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[property] == nil, "Consumer layout must not allocate a computed value slot")
        }
    }

    #if os(macOS)
    @Test(arguments: [Mode.source, .artifact])
    func nativeReferenceExchangeUsesIdentityAndRetainsNull(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            data class EqualValue(val number: Int)
            fun report(condition: Boolean) { println(if (condition) "true" else "false") }
            fun main() {
                val first = EqualValue(1)
                val equal = EqualValue(1)
                val replacement = EqualValue(2)
                val ref: AtomicReference<Any> = AtomicReference<Any>(size = first)
                report(first == equal && first !== equal)
                report(ref.get() === first)
                report(ref.compareAndExchange(expect = equal, update = replacement) === first)
                report(ref.get() === first)
                report(ref.compareAndExchange(expect = first, update = replacement) === first)
                report(ref.get() === replacement)
                ref.set(null)
                report(ref.get() == null)
                report(ref.compareAndExchange(expect = null, update = first) == null)
                report(ref.value === first)
                ref.value = null
                report(ref.value == null)
                ref.store(first)
                report(ref.load() === first)
                report(ref.exchange(new = replacement) === first)
                report(ref.getAndSet(newValue = null) === replacement)
                report(ref.load() == null)
            }
            """
        let ctx = try context(mode: mode, usage: usage, emit: .executable, in: directory)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: directory.appendingPathComponent("consumer").path, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == String(repeating: "true\n", count: 14))
    }
    #endif
}

extension JavaAtomicReferenceCoreSourceTests {
    // Exact pre-migration Java-reference extension slice, used to produce a
    // legal current-hash artifact with the legacy declaration representation.
    private var oldReferenceExtensions: String {
        """
            package java.util.concurrent.atomic

            public fun <T> AtomicReference<T>.compareAndSet(expectedValue: T, newValue: T): Boolean =
                compareAndExchange(expectedValue, newValue) === expectedValue

            public fun <T> AtomicReference<T>.weakCompareAndSet(expect: T, update: T): Boolean =
                compareAndSet(expect, update)

            public fun <T> AtomicReference<T>.lazySet(newValue: T): Unit = store(newValue)

            public fun <T> AtomicReference<T>.getAndUpdate(transform: (T) -> T): T {
                while (true) {
                    val old = load()
                    val newValue = transform(old)
                    if (compareAndSet(old, newValue)) return old
                }
            }

            public fun <T> AtomicReference<T>.updateAndGet(transform: (T) -> T): T {
                while (true) {
                    val old = load()
                    val newValue = transform(old)
                    if (compareAndSet(old, newValue)) return newValue
                }
            }

            public fun <T> AtomicReference<T>.getAndAccumulate(x: T, accumulator: (T, T) -> T): T {
                while (true) {
                    val old = load()
                    val newValue = accumulator(old, x)
                    if (compareAndSet(old, newValue)) return old
                }
            }

            public fun <T> AtomicReference<T>.accumulateAndGet(x: T, accumulator: (T, T) -> T): T {
                while (true) {
                    val old = load()
                    val newValue = accumulator(old, x)
                    if (compareAndSet(old, newValue)) return newValue
                }
            }
            """
    }

    @Test(arguments: [Mode.source, .artifact, .legacyArtifact])
    func javaCASAndCallbackMembersOwnTheSurfaceWithCompatibilityAliases(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let argument = mode.sourceOwned ? "Any" : "Any?"
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            import java.util.concurrent.atomic.compareAndSet as aliasCAS
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import java.util.concurrent.atomic.lazySet as aliasLazy
            import java.util.concurrent.atomic.getAndUpdate as aliasOld
            import java.util.concurrent.atomic.updateAndGet as aliasNew
            import java.util.concurrent.atomic.getAndAccumulate as aliasAccOld
            import java.util.concurrent.atomic.accumulateAndGet as aliasAccNew
            fun probe(ref: AtomicReference<\(argument)>, aliasRef: AtomicReference<Any?>) {
                ref.compareAndSet(expectedValue = null, newValue = null)
                ref.weakCompareAndSet(expect = null, update = null)
                ref.lazySet(newValue = null)
                val old: Any? = ref.getAndUpdate(transform = { null })
                val next: Any? = ref.updateAndGet(transform = { null })
                val accOld: Any? = ref.getAndAccumulate(x = null, accumulator = { _, incoming -> incoming })
                val accNew: Any? = ref.accumulateAndGet(x = null, accumulator = { _, incoming -> incoming })
                aliasRef.aliasCAS(expectedValue = null, newValue = null)
                aliasRef.aliasWeak(expect = null, update = null)
                aliasRef.aliasLazy(newValue = null)
                aliasRef.aliasOld(transform = { null })
                aliasRef.aliasNew(transform = { null })
                aliasRef.aliasAccOld(x = null, accumulator = { _, incoming -> incoming })
                aliasRef.aliasAccNew(x = null, accumulator = { _, incoming -> incoming })
            }
            """
        let ctx = try context(mode: mode, usage: usage, emit: .kirDump, in: directory,
                              legacyReferenceExtensions: oldReferenceExtensions)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let owner = try #require(ctx.symbol(ownerName))
        let ownerFQName = ownerName.split(separator: ".").map { ctx.interner.intern(String($0)) }
        let package = Array(ownerFQName.dropLast())
        let rows = [("compareAndSet", "aliasCAS", ["expectedValue", "newValue"], 0),
                    ("weakCompareAndSet", "aliasWeak", ["expect", "update"], 0),
                    ("lazySet", "aliasLazy", ["newValue"], 0),
                    ("getAndUpdate", "aliasOld", ["transform"], 1),
                    ("updateAndGet", "aliasNew", ["transform"], 1),
                    ("getAndAccumulate", "aliasAccOld", ["x", "accumulator"], 2),
                    ("accumulateAndGet", "aliasAccNew", ["x", "accumulator"], 2)]
        for (name, alias, labels, callbackArity) in rows {
            let ordinary = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            let aliases = sema.symbols.lookupAll(fqName: package + [ctx.interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            #expect(ordinary.count == (mode.sourceOwned ? 1 : 0))
            let aliasID = try #require(aliases.count == 1 ? aliases.first : nil)
            let aliasSignature = try #require(sema.symbols.functionSignature(for: aliasID))
            let aliasParameter = try #require(aliasSignature.typeParameterSymbols.first)
            func expectStrictAliasT(_ type: TypeID) {
                guard case let .typeParam(parameter) = sema.types.kind(of: type) else {
                    Issue.record("Expected historical Kotlin type parameter for alias \(name)")
                    return
                }
                #expect(parameter.symbol == aliasParameter)
                #expect(parameter.nullability == .nonNull)
            }
            if callbackArity == 0 {
                aliasSignature.parameterTypes.forEach(expectStrictAliasT)
            } else {
                if callbackArity == 2 { expectStrictAliasT(aliasSignature.parameterTypes[0]) }
                let callback = try #require(aliasSignature.parameterTypes.last)
                guard case let .functionType(function) = sema.types.kind(of: callback) else {
                    Issue.record("Expected historical callback for alias \(name)")
                    continue
                }
                #expect(function.params.count == callbackArity)
                function.params.forEach(expectStrictAliasT)
                expectStrictAliasT(function.returnType)
                expectStrictAliasT(aliasSignature.returnType)
            }
            let member = mode.sourceOwned ? try #require(ordinary.first) : aliasID
            for (spelling, expected) in [(name, member), (alias, aliasID)] {
                let calls = memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                let call = try #require(calls.count == 1 ? calls.first : nil)
                #expect(sema.bindings.callBinding(for: call)?.chosenCallee == expected)
            }
            if mode.imported {
                #expect(sema.symbols.isImportedStdlibSymbol(aliasID))
                if mode.sourceOwned { #expect(sema.symbols.isImportedStdlibSymbol(member)) }
            }
            if mode == .source {
                let aliasDeclaration = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).first {
                    sema.bindings.declSymbols[$0] == aliasID
                })
                guard case let .funDecl(function) = ast.arena.decl(aliasDeclaration),
                      case let .expr(body, _) = function.body else {
                    Issue.record("Expected one forwarding expression for \(name)")
                    continue
                }
                let chosen = sema.bindings.callBinding(for: body)?.chosenCallee
                #expect(chosen == member, "Alias must delegate to the ordinary member")
            }
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            if mode.sourceOwned {
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(!sema.symbols.isSyntheticStubSymbol(member))
                let typeParameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
                func expectPlatformT(_ type: TypeID) {
                    guard case let .typeParam(parameter) = sema.types.kind(of: type) else {
                        Issue.record("Expected flexible class type parameter for \(name)")
                        return
                    }
                    #expect(parameter.symbol == typeParameter)
                    #expect(parameter.nullability == .platformType)
                }
                if callbackArity == 0 {
                    signature.parameterTypes.forEach(expectPlatformT)
                    #expect(signature.returnType == (name == "lazySet" ? sema.types.unitType : sema.types.booleanType))
                } else {
                    if callbackArity == 2 { expectPlatformT(signature.parameterTypes[0]) }
                    let callback = try #require(signature.parameterTypes.last)
                    guard case let .functionType(function) = sema.types.kind(of: callback) else {
                        Issue.record("Missing ordinary callback type for \(name)")
                        continue
                    }
                    #expect(function.params.count == callbackArity)
                    function.params.forEach(expectPlatformT)
                    expectPlatformT(function.returnType)
                    expectPlatformT(signature.returnType)
                }
            }
        }
    }

    @Test
    func ordinaryLexicalExtensionMemberPrecedenceControl() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            package ordinary
            class Box<T> { fun choose(v: T): Int = 1; fun fallback(v: Int): Int = 4 }
            fun <T> Box<T>.choose(v: T): Int = this.choose(v)
            fun <T> Box<T>.other(v: T): Int = this.choose(v)
            fun <T> Box<T>.fallback(v: String): Int = 3
            fun <T> same(ref: Box<T>, v: T): Int = ref.choose(v)
            fun probe(ref: Box<String>): Int = ref.fallback("a")
            fun control(ref: Box<String>): Int = ref.fallback(4)
            """
        let ctx = try context(mode: .bare, usage: usage, emit: .kirDump, in: directory)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        func chosenNames(_ spelling: String) -> [String] {
            memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner).compactMap {
                guard let chosen = sema.bindings.callBinding(for: $0)?.chosenCallee else { return nil }
                return sema.symbols.symbol(chosen)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
            }
        }
        #expect(chosenNames("choose") == Array(repeating: "ordinary.Box.choose", count: 3))
        #expect(chosenNames("fallback").sorted() == ["ordinary.Box.fallback", "ordinary.fallback"])
    }

    @Test(arguments: [Mode.source, .artifact, .legacyArtifact])
    func realAtomicMemberPrecedesLegacyPackageExtension(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = """
            package java.util.concurrent.atomic
            public fun <T> AtomicReference<T>.get(): T = this.load()
            public fun <T> AtomicReference<T>.get(tag: String): String = tag
            """
        let usage = """
            package java.util.concurrent.atomic
            fun <T> direct(ref: AtomicReference<T>): T = ref.get()
            fun <T> AtomicReference<T>.viaThis(): T = this.get()
            fun <T> withTag(ref: AtomicReference<T>): String = ref.get("tag")
            """
        let ctx = try context(mode: mode, usage: usage, emit: .kirDump, in: directory,
                              fixtureExtensions: fixture)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let calls = memberCallExprIDs(named: "get", in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == 3)
        for call in calls {
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected explicit member or extension call")
                continue
            }
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            // When the receiver has a real applicable member, it wins even
            // within the extension package; the one-argument extension is
            // still selected after the zero-argument member is inapplicable.
            let expected = args.isEmpty && mode.sourceOwned
                ? ownerName + ".get" : "java.util.concurrent.atomic.get"
            #expect(name == expected)
            if mode == .artifact && args.isEmpty {
                #expect(sema.symbols.isImportedStdlibSymbol(chosen))
            }
        }
    }

    @Test(arguments: [Mode.source, .artifact, .legacyArtifact])
    func atomicLexicalPackageGenericMemberPrecedence(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            package java.util.concurrent.atomic
            fun <T> genericProbe(ref: AtomicReference<T>, v: T): Boolean = ref.compareAndSet(v, v)
            fun <T> AtomicReference<T>.genericOther(v: T): Boolean = this.compareAndSet(v, v)
            """
        let ctx = try context(mode: mode, usage: usage, emit: .kirDump, in: directory,
                              legacyReferenceExtensions: oldReferenceExtensions)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let calls = memberCallExprIDs(named: "compareAndSet", in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
        let chosenNames: [String] = calls.compactMap { id in
            guard let chosen = sema.bindings.callBinding(for: id)?.chosenCallee else { return nil }
                return sema.symbols.symbol(chosen)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        let expected = mode.sourceOwned ? ownerName + ".compareAndSet" : "java.util.concurrent.atomic.compareAndSet"
        #expect(chosenNames == Array(repeating: expected, count: 2))
    }

    @Test
    func genericDirectReferenceMemberPrecedence() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            fun <T> genericProbe(ref: AtomicReference<T>, v: T): Boolean = ref.compareAndSet(v, v)
            """
        let ctx = try context(mode: .source, usage: usage, emit: .kirDump, in: directory)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "compareAndSet", in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
        let chosen = calls.first.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(chosen.flatMap { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve).joined(separator: ".") } == ownerName + ".compareAndSet")
    }

    @Test(arguments: [Mode.source, .artifact, .legacyArtifact])
    func explicitCompatibilityAliasKeepsHistoricalStrictTypeArgument(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            import java.util.concurrent.atomic.compareAndSet as oldCAS
            fun probe(ref: AtomicReference<Any>) {
                ref.oldCAS(expectedValue = null, newValue = null)
            }
            """
        let ctx = try context(mode: mode, usage: usage, emit: .kirDump, in: directory,
                              legacyReferenceExtensions: oldReferenceExtensions)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" || $0.code == "KSWIFTK-SEMA-0002" },
            "Explicit Kotlin compatibility aliases retained their strict T contract: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func javaReferenceCASAndCallbackSurfaceIsNotManufacturedWithoutSource() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            fun probe(ref: AtomicReference<Any?>) {
                ref.compareAndSet(null, null)
                ref.weakCompareAndSet(null, null)
                ref.lazySet(null)
                ref.getAndUpdate { null }
                ref.updateAndGet { null }
                ref.getAndAccumulate(null) { _, incoming -> incoming }
                ref.accumulateAndGet(null) { _, incoming -> incoming }
            }
            """
        let ctx = try context(mode: .bare, usage: usage, emit: .kirDump, in: directory)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let owner = ownerName.split(separator: ".").map { ctx.interner.intern(String($0)) }
        let package = Array(owner.dropLast())
        #expect(ctx.diagnostics.hasError)
        for name in ["compareAndSet", "weakCompareAndSet", "lazySet", "getAndUpdate",
                     "updateAndGet", "getAndAccumulate", "accumulateAndGet"] {
            #expect(sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern(name)]).isEmpty)
            #expect(sema.symbols.lookupAll(fqName: package + [ctx.interner.intern(name)]).isEmpty)
        }
    }

    #if os(macOS)
    @Test(arguments: [Mode.source, .artifact])
    func nativeJavaReferenceCASAndCallbacksRetainNullAndIdentityRetry(mode: Mode) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let usage = """
            import java.util.concurrent.atomic.AtomicReference
            import java.util.concurrent.atomic.compareAndSet as aliasCAS
            import java.util.concurrent.atomic.getAndUpdate as aliasOld
            data class EqualToken(val n: Int)
            fun report(condition: Boolean) { println(if (condition) "true" else "false") }
            fun main() {
                val ref = AtomicReference<Any>(size = null)
                report(ref.compareAndSet(null, null))
                report(ref.weakCompareAndSet(null, null))
                ref.lazySet(null)
                report(ref.get() == null)
                val first = EqualToken(7)
                val equalDistinct = EqualToken(7)
                val next = EqualToken(8)
                ref.lazySet(first)
                report(!ref.aliasCAS(equalDistinct, next))
                report(ref.get() === first)
                report(ref.compareAndSet(first, next))
                report(ref.get() === next)
                ref.set(null)
                val aliasRef = AtomicReference<Any?>(size = null)
                report(aliasRef.aliasOld { null } == null)
                report(ref.updateAndGet { null } == null)
                report(ref.getAndAccumulate(null) { _, incoming -> incoming } == null)
                report(ref.accumulateAndGet(null) { _, incoming -> incoming } == null)
                ref.set(first)
                var calls = 0
                var observedIdentity = true
                val old = ref.getAndUpdate { current ->
                    calls += 1
                    if (calls == 1) ref.set(equalDistinct)
                    observedIdentity = observedIdentity && (current === first || current === equalDistinct)
                    next
                }
                report(calls == 2 && observedIdentity)
                report(old === equalDistinct)
                report(ref.get() === next)
                ref.set(first)
                var threw = false
                try {
                    ref.getAndUpdate { throw Throwable("callback") }
                } catch (e: Throwable) {
                    threw = true
                }
                report(threw && ref.get() === first)
            }
            """
        let ctx = try context(mode: mode, usage: usage, emit: .executable, in: directory)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: directory.appendingPathComponent("consumer").path, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == String(repeating: "true\n", count: 15))
    }
    #endif
}
