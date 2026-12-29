@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AtomicBooleanOrdinaryLookupTests {

    @Test(arguments: [false, true])
    func javaBooleanNativeCompatibilityUsesOrdinarySourceWhenAvailable(hasBundledSource: Bool) throws {
        let path = "java-atomic-boolean-native.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let additionalSource = hasBundledSource ? """
            import java.util.concurrent.atomic.compareAndSet as aliasCompare
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import java.util.concurrent.atomic.lazySet as aliasLazy
            fun sourceOnly(a: AtomicBoolean): Boolean {
                a.compareAndSet(expectedValue = true, newValue = false)
                a.weakCompareAndSet(expect = false, update = true)
                a.lazySet(newValue = false)
                a.aliasCompare(true, false)
                a.aliasWeak(false, true)
                a.aliasLazy(false)
                return a.get()
            }
            """ : ""
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.util.concurrent.atomic.AtomicBoolean
            \(additionalSource)
            fun probe(): Boolean {
                val a = AtomicBoolean(size = false)
                a.value = true
                a.store(value = false)
                a.exchange(new = true)
                a.compareAndExchange(expect = true, update = false)
                a.set(value = true)
                a.getAndSet(newValue = false)
                return a.get() == a.value && !a.load()
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicBoolean.kt", "Atomics.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/java/util/concurrent/atomic/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["java", "util", "concurrent", "atomic", "AtomicBoolean"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.isSourceBackedSymbol(owner) == hasBundledSource)
        for name in ["<init>", "load", "store", "exchange", "compareAndExchange", "get", "set", "getAndSet", "value"] {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                let kind = sema.symbols.symbol($0)?.kind
                return kind == .function || kind == .constructor || kind == .property
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name) must have one owner")
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            if name == "value" {
                #expect(sema.symbols.propertyType(for: member) == sema.types.booleanType)
                #expect(sema.symbols.symbol(member)?.flags.contains(.mutable) == true)
            }
        }
        let ast = try #require(ctx.ast)
        let package = Array(fqName.dropLast())
        let bool = sema.types.booleanType
        for (name, alias, labels, result) in [
            ("compareAndSet", "aliasCompare", ["expectedValue", "newValue"], bool),
            ("weakCompareAndSet", "aliasWeak", ["expect", "update"], bool),
            ("lazySet", "aliasLazy", ["newValue"], sema.types.unitType),
        ] {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            if !hasBundledSource {
                #expect(members.isEmpty)
                continue
            }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.parameterTypes == Array(repeating: bool, count: labels.count))
            #expect(signature.returnType == result)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
            let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            #expect(chosen != member)
            #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
        }

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        for link in ["kk_atomic_bool_create", "__kk_atomic_bool_load", "__kk_atomic_bool_exchange", "__kk_atomic_bool_compareAndExchange"] {
            #expect(callees.contains(link))
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func canonicalBooleanSurfaceUsesMembersFromTypeOnlyImport(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun read(flag: AtomicBoolean): Boolean = flag.load()
            fun swap(flag: AtomicBoolean): Boolean = flag.exchange(newValue = false)
            fun exchange(flag: AtomicBoolean): Boolean = flag.compareAndExchange(expectedValue = false, newValue = true)
            fun change(flag: AtomicBoolean): Boolean = flag.compareAndSet(expectedValue = true, newValue = false)
            fun save(flag: AtomicBoolean) { flag.store(newValue = true) }
            fun render(flag: AtomicBoolean): String = flag.toString()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("AtomicBoolean")]))
        for name in ["load", "exchange", "compareAndExchange", "compareAndSet", "store", "toString"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == owner)
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(!names.atomicMigrationReceiverFQNames.contains(pkg + [ctx.interner.intern("AtomicBoolean")]))
        #expect(!names.atomicMigrationReceiverFQNames.contains(["kotlin", "concurrent", "AtomicBoolean"].map(ctx.interner.intern)))
        #expect(!names.atomicMigrationReceiverFQNames.contains(["java", "util", "concurrent", "atomic", "AtomicBoolean"].map(ctx.interner.intern)))
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func legacyBooleanSurfaceUsesMembersFromTypeOnlyImport(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import kotlin.concurrent.AtomicBoolean
            fun core(flag: AtomicBoolean): Boolean {
                flag.load()
                flag.store(value = true)
                flag.exchange(new = false)
                flag.compareAndExchange(expect = false, update = true)
                flag.get()
                flag.set(value = false)
                flag.getAndSet(newValue = true)
                flag.compareAndSet(expectedValue = true, newValue = false)
                flag.getAndUpdate(transform = { !it })
                flag.updateAndGet(transform = { !it })
                flag.fetchAndUpdate(transform = { !it })
                flag.toString()
                return flag.value
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ownerFQName = ["kotlin", "concurrent", "AtomicBoolean"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
        for name in ["load", "store", "exchange", "compareAndExchange", "get", "set", "getAndSet",
                     "compareAndSet", "getAndUpdate", "updateAndGet", "fetchAndUpdate", "toString"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == owner)
            #expect(sema.symbols.symbol(chosen)?.fqName == ownerFQName + [ctx.interner.intern(name)])
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(!names.atomicMigrationReceiverFQNames.contains(ownerFQName))
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func explicitCompatibilityAliasesRemainVisible(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            import kotlin.concurrent.atomics.store as legacyStore
            import kotlin.concurrent.atomics.toString as legacyRender
            import kotlin.concurrent.AtomicBoolean as CompatAtomicBoolean
            import kotlin.concurrent.compareAndSet as compatCompare
            import kotlin.concurrent.getAndUpdate as compatUpdate
            import java.util.concurrent.atomic.AtomicBoolean as JavaAtomicBoolean
            import java.util.concurrent.atomic.compareAndSet as javaCompare
            import java.util.concurrent.atomic.weakCompareAndSet as javaWeak
            import java.util.concurrent.atomic.lazySet as javaLazy
            fun save(flag: AtomicBoolean) { flag.legacyStore(value = true) }
            fun render(flag: AtomicBoolean): String = flag.legacyRender()
            fun compatibilityAliases(flag: CompatAtomicBoolean): Boolean {
                flag.compatCompare(true, false)
                return flag.compatUpdate { !it }
            }
            fun javaMembers(flag: JavaAtomicBoolean): Boolean {
                flag.load()
                flag.store(value = true)
                flag.exchange(new = false)
                flag.compareAndExchange(expect = false, update = true)
                flag.get()
                flag.set(value = false)
                flag.getAndSet(newValue = true)
                flag.compareAndSet(expectedValue = true, newValue = false)
                flag.weakCompareAndSet(expect = false, update = true)
                flag.lazySet(newValue = false)
                return flag.value
            }
            fun javaAliases(flag: JavaAtomicBoolean) {
                flag.javaCompare(false, true)
                flag.javaWeak(true, false)
                flag.javaLazy(false)
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (alias, name) in [("legacyStore", "store"), ("legacyRender", "toString")] {
            let call = try #require(memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == ["kotlin", "concurrent", "atomics", name].map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        for (alias, name) in [("compatCompare", "compareAndSet"), ("compatUpdate", "getAndUpdate")] {
            let call = try #require(memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == ["kotlin", "concurrent", name].map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let javaFQName = javaPackage + [ctx.interner.intern("AtomicBoolean")]
        let javaOwner = try #require(sema.symbols.lookupNominal(fqName: javaFQName))
        let properties = sema.symbols.lookupAll(fqName: javaFQName + [ctx.interner.intern("value")])
            .filter { sema.symbols.symbol($0)?.kind == .property }
        let value = try #require(properties.count == 1 ? properties.first : nil)
        #expect(sema.symbols.parentSymbol(for: value) == javaOwner)
        #expect(mode.matchesOrigin(of: value, in: ctx))
        #expect(sema.symbols.propertyType(for: value) == sema.types.booleanType)
        #expect(sema.symbols.symbol(value)?.flags.contains(.mutable) == true)
        for name in ["load", "store", "exchange", "compareAndExchange", "get", "set", "getAndSet",
                     "compareAndSet", "weakCompareAndSet", "lazySet"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == javaOwner)
            #expect(sema.symbols.symbol(chosen)?.fqName == javaFQName + [ctx.interner.intern(name)])
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        for (alias, name) in [("javaCompare", "compareAndSet"), ("javaWeak", "weakCompareAndSet"), ("javaLazy", "lazySet")] {
            let calls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == javaPackage + [ctx.interner.intern(name)])
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
    }

    @Test
    func unimportedLegacyParameterNameDoesNotBecomeAnImplicitMember() throws {
        _ = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun save(flag: AtomicBoolean) { flag.store(value = true) }
            """, expecting: [.error(atLeast: true)], includeStdlib: true,
            allowDefaultStdlibLibrary: false)
    }

    @Test
    func noStdlibCoreBootstrapStillResolves() throws {
        _ = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun core(flag: AtomicBoolean): Boolean {
                flag.store(true)
                flag.exchange(false)
                return flag.compareAndExchange(false, true) == flag.load()
            }
            """, includeStdlib: false)
    }

    @Test(arguments: [false, true])
    func legacyCompatibilityHandleUsesOrdinarySourceWhenAvailable(hasBundledSource: Bool) throws {
        let path = "legacy-atomic-boolean-probe.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let sourceOnly = hasBundledSource ? """
            import kotlin.concurrent.compareAndSet as aliasSet
            import kotlin.concurrent.getAndUpdate as aliasGet
            import kotlin.concurrent.updateAndGet as aliasNew
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            fun updates(flag: AtomicBoolean): Boolean {
                flag.compareAndSet(expectedValue = true, newValue = false)
                flag.getAndUpdate(transform = { !it })
                flag.updateAndGet(transform = { !it })
                flag.fetchAndUpdate(transform = { !it })
                flag.aliasSet(true, false)
                flag.aliasGet { !it }
                flag.aliasNew { !it }
                return flag.aliasFetch { !it }
            }
            """ : ""
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.concurrent.AtomicBoolean
            \(sourceOnly)
            fun probe(): Boolean {
                val flag = AtomicBoolean(size = false)
                flag.value = true
                flag.store(value = false)
                flag.exchange(new = true)
                flag.compareAndExchange(expect = true, update = false)
                flag.set(value = true)
                flag.getAndSet(newValue = false)
                flag.toString()
                return flag.get() == flag.value && !flag.load()
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicBoolean.kt", "AtomicMigration.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "concurrent", "AtomicBoolean"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.isSourceBackedSymbol(owner) == hasBundledSource)
        let memberNames = ["<init>", "load", "store", "exchange", "compareAndExchange", "get", "set", "getAndSet", "value"]
        for name in memberNames {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                let kind = sema.symbols.symbol($0)?.kind
                return kind == .function || kind == .constructor || kind == .property
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name) must have one owner")
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            if name == "value" {
                #expect(sema.symbols.propertyType(for: member) == sema.types.booleanType)
                #expect(sema.symbols.symbol(member)?.flags.contains(.mutable) == true)
            }
        }
        let ast = try #require(ctx.ast)
        let package = Array(fqName.dropLast())
        let bool = sema.types.booleanType
        for (name, alias, labels) in [
            ("compareAndSet", "aliasSet", ["expectedValue", "newValue"]),
            ("getAndUpdate", "aliasGet", ["transform"]),
            ("updateAndGet", "aliasNew", ["transform"]),
            ("fetchAndUpdate", "aliasFetch", ["transform"]),
        ] {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            if !hasBundledSource {
                #expect(members.isEmpty)
                continue
            }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.returnType == bool)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            if name == "compareAndSet" {
                #expect(signature.parameterTypes == [bool, bool])
            } else {
                let parameter = try #require(signature.parameterTypes.count == 1 ? signature.parameterTypes.first : nil)
                guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected an ordinary Boolean callback")
                    continue
                }
                #expect(transform.params == [bool])
                #expect(transform.returnType == bool)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
            let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            #expect(chosen != member)
            #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
        }

        let module = try #require(ctx.kir)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        for name in ["kk_atomic_bool_create", "__kk_atomic_bool_load", "__kk_atomic_bool_exchange", "__kk_atomic_bool_compareAndExchange"] {
            #expect(extractCallees(from: probe, interner: ctx.interner).contains(name))
        }
        if hasBundledSource {
            let ast = try #require(ctx.ast)
            let call = try #require(memberCallExprIDs(named: "toString", in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let member = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.stringType)
        }
    }
}
