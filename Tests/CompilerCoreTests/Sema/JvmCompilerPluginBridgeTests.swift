#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Tests dynamic loading, inspection, Sema transformations (Phase 2),
/// and Lowering/IR transformations (Phase 3) of real kotlinc compiler plugin JARs
/// via `JvmPluginHostClient` and `JvmCompilerPlugin`.
@Suite
struct JvmCompilerPluginBridgeTests {

    private let allOpenJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/allopen-compiler-plugin.jar"
    private let noArgJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/noarg-compiler-plugin.jar"
    private let parcelizeJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/parcelize-compiler.jar"
    private let serializationJarPath = "/opt/homebrew/Cellar/kotlin/2.4.21/libexec/lib/kotlinx-serialization-compiler-plugin.jar"

    // MARK: - Phase 1: Inspection & Option Validation

    @Test
    func testHostInspectsAllOpenJar() throws {
        guard FileManager.default.fileExists(atPath: allOpenJarPath) else {
            return
        }
        let result = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: allOpenJarPath)
        #expect(result.pluginId == "org.jetbrains.kotlin.allopen")
        #expect(result.commandLineProcessor == "org.jetbrains.kotlin.allopen.AllOpenCommandLineProcessor")
        #expect(result.registrar == "org.jetbrains.kotlin.allopen.AllOpenComponentRegistrar")

        let optionNames = Set(result.options.map(\.name))
        #expect(optionNames.contains("annotation"))
        #expect(optionNames.contains("preset"))
    }

    @Test
    func testHostInspectsNoArgJar() throws {
        guard FileManager.default.fileExists(atPath: noArgJarPath) else {
            return
        }
        let result = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: noArgJarPath)
        #expect(result.pluginId == "org.jetbrains.kotlin.noarg")
        #expect(result.commandLineProcessor == "org.jetbrains.kotlin.noarg.NoArgCommandLineProcessor")

        let optionNames = Set(result.options.map(\.name))
        #expect(optionNames.contains("annotation"))
        #expect(optionNames.contains("invokeInitializers"))
    }

    @Test(arguments: [0, 1, 2])
    func testNormalRegistrySynthesizesOneNoArgConstructor(dynamicCopies: Int) throws {
        if dynamicCopies > 0 {
            guard FileManager.default.fileExists(atPath: noArgJarPath) else { return }
        }
        let source = """
        package com.example
        annotation class Entity
        interface Marker
        open class Base<T>(val value: T? = null)
        @Entity class Child<T>(value: T) : Marker, Base<T>(value)
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = Array(repeating: "-Xplugin=\(noArgJarPath)", count: dynamicCopies) + [
                "plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity",
                "plugin:org.jetbrains.kotlin.noarg:invokeInitializers=true",
            ]
            let ctx = makeCompilationContext(
                inputs: paths, emit: .kirDump, frontendFlags: flags,
                includeStdlib: false, allowDynamicJVMPlugins: dynamicCopies > 0
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError)
            let noArg = ctx.compilerPlugins().filter { $0.id == NoArgPlugin().id }
            try #require(noArg.count == 1)
            #expect((noArg[0] is JvmCompilerPlugin) == (dynamicCopies > 0))
            let sema = try #require(ctx.sema)
            let child = try #require(lookupSymbol(named: "Child", in: sema, interner: ctx.interner))
            let base = try #require(lookupSymbol(named: "Base", in: sema, interner: ctx.interner))
            let generated = sema.pluginGeneratedConstructors.keys.filter { sema.symbols.parentSymbol(for: $0) == child }
            try #require(generated.count == 1)
            let ctor = try #require(generated.first)
            let declaration = try #require(sema.symbols.symbol(ctor))
            let signature = try #require(sema.symbols.functionSignature(for: ctor))
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: ctor))
            #expect(declaration.visibility == .public && declaration.flags.contains(.synthetic))
            #expect(signature.parameterTypes.isEmpty && signature.classTypeParameterCount == 1)
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == base)
            let genericParameter = try #require(signature.typeParameterSymbols.first)
            #expect(binding.substitutedTypeArguments == [sema.types.make(.typeParam(TypeParamType(symbol: genericParameter)))])
            #expect(sema.symbols.annotations(for: ctor).contains {
                $0.annotationFQName == "kotlin.Deprecated" && $0.arguments == ["level=HIDDEN"]
            })
            #expect(sema.pluginGeneratedConstructors[ctor]?.runsInitializers == true)
            let kir = try #require(ctx.kir)
            #expect(kir.arena.function(for: ctor)?.params.count == 1)
        }
    }

    @Test
    func testHostInspectsParcelizeJar() throws {
        guard FileManager.default.fileExists(atPath: parcelizeJarPath) else {
            return
        }
        let result = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: parcelizeJarPath)
        #expect(result.pluginId == "org.jetbrains.kotlin.parcelize")

        let optionNames = Set(result.options.map(\.name))
        #expect(optionNames.contains("additionalAnnotation"))
    }

    @Test
    func testDynamicPluginWarnsOnUnknownOptionInSema() throws {
        guard FileManager.default.fileExists(atPath: allOpenJarPath) else {
            return
        }
        let source = """
        package com.example

        class Hello
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(allOpenJarPath)",
                "plugin:org.jetbrains.kotlin.allopen:unknownOption=value",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runSema(ctx)
            let warnings = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PLUGIN-0001" }
            #expect(!warnings.isEmpty, "expected warning KSWIFTK-PLUGIN-0001 for unknown option")
        }
    }

    // MARK: - Phase 2: Sema Dynamic Transformation

    @Test
    func testDynamicAllOpenTransformsSema() throws {
        guard FileManager.default.fileExists(atPath: allOpenJarPath) else {
            return
        }
        let source = """
        package com.example

        annotation class OpenMe

        @OpenMe
        class Service {
            fun doWork(): Int = 42
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(allOpenJarPath)",
                "plugin:org.jetbrains.kotlin.allopen:annotation=com.example.OpenMe",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runSema(ctx)
            let sema = try #require(ctx.sema)

            let serviceSymbolID = try #require(lookupSymbol(named: "Service", in: sema, interner: ctx.interner))
            let serviceSymbol = try #require(sema.symbols.symbol(serviceSymbolID))
            #expect(serviceSymbol.flags.contains(.openType), "Class annotated with @OpenMe should become open")

            let doWorkSymbolID = try #require(lookupMember(named: "doWork", on: serviceSymbolID, in: sema, interner: ctx.interner))
            let doWorkSymbol = try #require(sema.symbols.symbol(doWorkSymbolID))
            #expect(doWorkSymbol.flags.contains(.openType), "Member of @OpenMe class should become open")
        }
    }

    // MARK: - Phase 3: Lowering & Synthetic Generation

    @Test
    func testDynamicNoArgTransformsSemaAndKIR() throws {
        guard FileManager.default.fileExists(atPath: noArgJarPath) else {
            return
        }
        let source = """
        package com.example

        annotation class MyEntity

        @MyEntity
        class User(val id: Int)
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(noArgJarPath)",
                "plugin:org.jetbrains.kotlin.noarg:annotation=com.example.MyEntity",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runToKIR(ctx)
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)

            let userSymbolID = try #require(lookupSymbol(named: "User", in: sema, interner: ctx.interner))
            let ctors = sema.symbols.lookupAll(
                fqName: sema.symbols.symbol(userSymbolID)!.fqName + [ctx.interner.intern("<init>")]
            ).filter {
                sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == userSymbolID
            }

            // Expect explicit primary constructor plus synthetic zero-arg constructor
            let zeroArgCtor = ctors.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
            }
            #expect(zeroArgCtor != nil, "Expected synthetic zero-arg constructor in Sema symbol table")

            if let zeroArgCtor {
                // In KIR, functions contain implicit receiver param; zero-arg ctor has params.count == 1
                let fn = kir.arena.function(for: zeroArgCtor)
                #expect(fn != nil, "Expected synthesized zero-arg constructor in KIR arena")
                if let fn {
                    #expect(fn.params.count == 1)
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func testNoArgSharedConstructorPreservesEachPluginPolicy(dynamic: Bool) throws {
        if dynamic {
            guard FileManager.default.fileExists(atPath: noArgJarPath) else { return }
        }
        let source = """
        package com.example
        annotation class Entity
        interface Marker
        open class Base<T>(val value: T? = null)
        @Entity class Child<T>(value: T) : Marker, Base<T>(value)
        open class Required(val value: Int)
        @Entity class Missing(val input: Int) : Required(input)
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let options = [
                "plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity",
                "plugin:org.jetbrains.kotlin.noarg:invokeInitializers=true",
            ]
            let flags = dynamic ? ["-Xplugin=\(noArgJarPath)"] + options : options
            let ctx = makeCompilationContext(
                inputs: paths, emit: .kirDump, frontendFlags: flags,
                includeStdlib: false, allowDynamicJVMPlugins: dynamic
            )
            // Exercise each production entry point separately. The normal
            // registry also installs the built-in plugin in dynamic mode.
            if dynamic {
                let plugins = ctx.compilerPlugins(using: { options in
                    CompilerPluginRegistry.plugins(for: options).filter { !($0 is NoArgPlugin) }
                })
                try #require(plugins.contains { $0 is JvmCompilerPlugin })
            }
            try runSema(ctx)
            #expect(ctx.compilerPlugins().contains { $0 is JvmCompilerPlugin } == dynamic)
            let sema = try #require(ctx.sema)
            let symbols = sema.symbols
            let child = try #require(lookupSymbol(named: "Child", in: sema, interner: ctx.interner))
            let base = try #require(lookupSymbol(named: "Base", in: sema, interner: ctx.interner))
            let missing = try #require(lookupSymbol(named: "Missing", in: sema, interner: ctx.interner))
            let childCtor = try #require(sema.pluginGeneratedConstructors.keys.first {
                symbols.parentSymbol(for: $0) == child
            })
            let declaration = try #require(symbols.symbol(childCtor))
            let signature = try #require(symbols.functionSignature(for: childCtor))
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: childCtor))
            #expect(declaration.visibility == .public)
            #expect(declaration.flags.contains(.synthetic))
            #expect(declaration.declSite == nil)
            #expect(declaration.name == symbols.symbol(child)?.name)
            #expect(signature.receiverType == signature.returnType)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.typeParameterSymbols == sema.types.nominalTypeParameterSymbols(for: child))
            #expect(signature.classTypeParameterCount == 1)
            #expect(symbols.parentSymbol(for: binding.chosenCallee) == base)
            let parameter = try #require(signature.typeParameterSymbols.first)
            #expect(binding.substitutedTypeArguments == [sema.types.make(.typeParam(TypeParamType(symbol: parameter)))])
            #expect(symbols.annotations(for: childCtor).contains {
                $0.annotationFQName == "kotlin.Deprecated" && $0.arguments == ["level=HIDDEN"]
            })
            #expect(sema.pluginGeneratedConstructors[childCtor]?.runsInitializers == true)

            let missingCtor = sema.pluginGeneratedConstructors.keys.first {
                symbols.parentSymbol(for: $0) == missing
            }
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            if dynamic {
                let generated = try #require(missingCtor)
                #expect(sema.bindings.constructorDelegationCallBinding(for: generated) == nil)
                #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0483" })
            } else {
                #expect(missingCtor == nil)
                #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0483" })
            }
        }
    }

    @Test
    func testDynamicParcelizeTransformsSemaAndKIR() throws {
        guard FileManager.default.fileExists(atPath: parcelizeJarPath) else {
            return
        }
        let stub = """
        package kotlinx.parcelize

        annotation class Parcelize
        """
        let source = """
        package com.example

        import kotlinx.parcelize.Parcelize

        @Parcelize
        class Record(val id: Int)
        """
        try withTemporaryFiles(contents: [stub, source]) { paths in
            let flags = [
                "-Xplugin=\(parcelizeJarPath)",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runToKIR(ctx)
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)

            let recordSymbolID = try #require(lookupSymbol(named: "Record", in: sema, interner: ctx.interner))
            let describeContentsID = lookupMember(named: "describeContents", on: recordSymbolID, in: sema, interner: ctx.interner)
            #expect(describeContentsID != nil, "Expected synthetic describeContents in SymbolTable")

            if let describeContentsID {
                let kirFn = kir.arena.function(for: describeContentsID)
                #expect(kirFn != nil, "Expected describeContents in KIR arena")
                if let kirFn {
                    #expect(!kirFn.body.isEmpty, "Expected lowered return instruction in describeContents")
                }
            }
        }
    }

    @Test
    func testDynamicPluginInstructionPlanLowersCustomMethod() throws {
        CompilerPluginRegistry.clearDynamicPluginsCache()
        defer { CompilerPluginRegistry.clearDynamicPluginsCache() }
        guard FileManager.default.fileExists(atPath: parcelizeJarPath) else {
            return
        }
        let source = """
        package com.example

        class CustomService
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let flags = [
                "-Xplugin=\(parcelizeJarPath)",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runSema(ctx)
            let sema = try #require(ctx.sema)

            // Inject an arbitrary instruction plan to verify the generic IR generation engine
            let serviceID = try #require(lookupSymbol(named: "CustomService", in: sema, interner: ctx.interner))
            let methodName = ctx.interner.intern("greeting")
            let methodSym = sema.symbols.define(
                kind: .function,
                name: methodName,
                fqName: sema.symbols.symbol(serviceID)!.fqName + [methodName],
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            sema.symbols.setParentSymbol(serviceID, for: methodSym)
            let methodType = sema.types.make(.classType(ClassType(classSymbol: serviceID, args: [], nullability: .nonNull)))
            sema.symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: methodType,
                    parameterTypes: [],
                    returnType: sema.types.stringType,
                    valueParameterSymbols: [],
                    typeParameterSymbols: [],
                    classTypeParameterCount: 0
                ),
                for: methodSym
            )

            // Find the dynamic plugin and register the plan
            let plugins = ctx.compilerPlugins()
            let dynamicPlugin = plugins.first(where: { $0 is JvmCompilerPlugin }) as? JvmCompilerPlugin
            let planBox = try #require(dynamicPlugin?.planBox)
            planBox.syntheticMethodSymbols[methodSym] = JvmSyntheticMethodPlan(
                classFqName: "com.example.CustomService",
                name: "greeting",
                returnType: "kotlin.String",
                instructions: [
                    JvmKIRInstructionPlan(kind: .returnString, stringValue: "Hello from dynamic IR!")
                ]
            )

            try BuildKIRPhase().run(ctx)
            try LoweringPhase().run(ctx)
            let kir = try #require(ctx.kir)
            let fn = kir.arena.function(for: methodSym)
            #expect(fn != nil, "Custom method must be lowered into KIR")
            if let fn {
                #expect(!fn.body.isEmpty, "Custom method must have generated instructions")
                let hasStringReturn = fn.body.contains { instr in
                    switch instr {
                    case let .constValue(_, val):
                        if case let .stringLiteral(interned) = val {
                            return ctx.interner.resolve(interned) == "Hello from dynamic IR!"
                        }
                    case let .returnValue(expr):
                        let idx = Int(expr.rawValue)
                        if idx >= 0 && idx < kir.arena.expressions.count,
                           case let .stringLiteral(interned) = kir.arena.expressions[idx] {
                            return ctx.interner.resolve(interned) == "Hello from dynamic IR!"
                        }
                    default:
                        break
                    }
                    return false
                }
                #expect(hasStringReturn, "Custom method body must contain the string literal from instruction plan")
            }
        }
    }

    @Test
    func testHostInspectsSerializationJar() throws {
        guard FileManager.default.fileExists(atPath: serializationJarPath) else {
            return
        }
        let result = try JvmPluginHostClient.shared.inspectPlugin(pluginJarPath: serializationJarPath)
        #expect(result.pluginId == "org.jetbrains.kotlinx.serialization")

        let optionNames = Set(result.options.map(\.name))
        #expect(optionNames.contains("disableIntrinsic"))
    }

    @Test
    func testDynamicSerializationTransformsSema() throws {
        guard FileManager.default.fileExists(atPath: serializationJarPath) else {
            return
        }
        let stub = """
        package kotlinx.serialization

        annotation class Serializable
        interface KSerializer<T>
        """
        let source = """
        package com.example

        import kotlinx.serialization.Serializable

        @Serializable
        class DynamicPayload(val name: String)
        """
        try withTemporaryFiles(contents: [stub, source]) { paths in
            let flags = [
                "-Xplugin=\(serializationJarPath)",
            ]
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .kirDump,
                frontendFlags: flags,
                includeStdlib: true, allowDynamicJVMPlugins: true
            )
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let payloadID = try #require(lookupSymbol(named: "DynamicPayload", in: sema, interner: ctx.interner))
            let info = try #require(sema.serializationClasses[payloadID])
            #expect(info.companionObjectSymbol != nil)
            #expect(info.companionSerializerMethod != nil)
            #expect(info.generatedSerializerClass != nil)
        }
    }

    // MARK: - Helpers

    private func lookupSymbol(named name: String, in sema: SemaModule, interner: StringInterner) -> SymbolID? {
        let interned = interner.intern(name)
        return sema.symbols.allSymbols().first { sym in
            sym.name == interned && !sym.flags.contains(.importedLibrary)
        }?.id
    }

    private func lookupMember(named name: String, on parentID: SymbolID, in sema: SemaModule, interner: StringInterner) -> SymbolID? {
        let interned = interner.intern(name)
        return sema.symbols.declaredChildren(of: parentID).first { childID in
            sema.symbols.symbol(childID)?.name == interned
        }
    }
}

extension JvmCompilerPluginBridgeTests {
    @Test
    func defaultHostComesFromCompilerResources() throws {
        let host = try #require(JvmPluginHostClient.shared.findJvmPluginHostSource(overridePath: nil))
        let expected = try JVMStdlibCatalog.resourceRoot()
            .deletingLastPathComponent()
            .appendingPathComponent("JvmPluginHost.java")
        #expect(URL(fileURLWithPath: host).standardizedFileURL == expected.standardizedFileURL)
        #expect(try String(contentsOf: expected, encoding: .utf8).contains("class JvmPluginHost"))
    }

    @Test
    func explicitHostRequiresAnAbsoluteRegularFile() throws {
        let directory = try makeTrustedPluginFixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let host = directory.appendingPathComponent("JvmPluginHost.java")
        try Data("final class JvmPluginHost {}".utf8).write(to: host)

        let client = JvmPluginHostClient.shared
        #expect(client.findJvmPluginHostSource(overridePath: host.path) == host.resolvingSymlinksInPath().standardized.path)
        #expect(client.findJvmPluginHostSource(overridePath: directory.path) == nil)
        #expect(client.findJvmPluginHostSource(overridePath: "JvmPluginHost.java") == nil)
        #expect(client.findJvmPluginHostSource(overridePath: directory.appendingPathComponent("missing.java").path) == nil)
    }
    @Test
    func javaDiscoveryRejectsUntrustedCandidatesAndReturnsCanonicalTarget() throws {
        let root = try makeTrustedPluginFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let good = root.appendingPathComponent("good", isDirectory: true)
        let bad = root.appendingPathComponent("bad", isDirectory: true)
        let group = root.appendingPathComponent("group", isDirectory: true)
        let home = root.appendingPathComponent("jdk", isDirectory: true)
        let bin = home.appendingPathComponent("bin", isDirectory: true)
        for directory in [good, bad, group, bin] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: directory.path)
        }
        let goodTarget = good.appendingPathComponent("real-java")
        let badJava = bad.appendingPathComponent("java")
        let groupJava = group.appendingPathComponent("java")
        for file in [goodTarget, badJava, groupJava] {
            // Discovery only: never execute the fixture.
            try Data("fixture".utf8).write(to: file)
            try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: file.path)
        }
        let goodJava = good.appendingPathComponent("java")
        try fm.createSymbolicLink(atPath: goodJava.path, withDestinationPath: goodTarget.path)
        try fm.createSymbolicLink(atPath: bin.appendingPathComponent("java").path, withDestinationPath: goodTarget.path)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o777)], ofItemAtPath: bad.path)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o775)], ofItemAtPath: group.path)

        let client = JvmPluginHostClient.shared
        let canonical = goodTarget.resolvingSymlinksInPath().standardized.path
        #expect(client.findJavaExecutable(javaHome: home.path, pathEnvironment: bad.path, commonPaths: []) == canonical)
        #expect(client.findJavaExecutable(javaHome: "relative", pathEnvironment: ":.:relative:\(bad.path):\(good.path)", commonPaths: []) == canonical)
        #expect(client.findJavaExecutable(javaHome: nil, pathEnvironment: bad.path, commonPaths: []) == nil)
        #expect(client.findJavaExecutable(javaHome: nil, pathEnvironment: "", commonPaths: [badJava.path, goodJava.path]) == canonical)

        // Existing trust policy permits administrative group-writable directories
        // (standard Homebrew). Assert group-directory rejection only for a
        // non-administrative group.
        let groupName = (try fm.attributesOfItem(atPath: group.path))[.groupOwnerAccountName] as? String
        if let groupName, !["admin", "wheel", "root", "sudo"].contains(groupName) {
            #expect(client.findJavaExecutable(javaHome: nil, pathEnvironment: group.path, commonPaths: []) == nil)
        }
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o775)], ofItemAtPath: goodTarget.path)
        #expect(client.findJavaExecutable(javaHome: home.path, pathEnvironment: good.path, commonPaths: [goodJava.path]) == nil)
    }

    @Test
    func hostOverrideAcceptsTrustedSymlinkAndRejectsUntrustedTarget() throws {
        let root = try makeTrustedPluginFixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let trusted = root.appendingPathComponent("JvmPluginHost.java")
        try Data("final class JvmPluginHost {}".utf8).write(to: trusted)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o644)], ofItemAtPath: trusted.path)
        let link = root.appendingPathComponent("trusted.java")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: trusted.path)
        let client = JvmPluginHostClient.shared
        #expect(client.findJvmPluginHostSource(overridePath: link.path) == trusted.resolvingSymlinksInPath().standardized.path)

        let unsafe = root.appendingPathComponent("unsafe", isDirectory: true)
        try fm.createDirectory(at: unsafe, withIntermediateDirectories: true)
        let unsafeFile = unsafe.appendingPathComponent("JvmPluginHost.java")
        try Data("fixture".utf8).write(to: unsafeFile)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o777)], ofItemAtPath: unsafe.path)
        let unsafeLink = root.appendingPathComponent("unsafe.java")
        try fm.createSymbolicLink(atPath: unsafeLink.path, withDestinationPath: unsafeFile.path)
        #expect(client.findJvmPluginHostSource(overridePath: unsafeLink.path) == nil)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o666)], ofItemAtPath: trusted.path)
        #expect(client.findJvmPluginHostSource(overridePath: link.path) == nil)
    }

    private func makeTrustedPluginFixture() throws -> URL {
        // Match TrustedFileSystemTests: temporaryDirectory commonly has an
        // untrusted world-writable ancestor (/tmp).
        let fm = FileManager.default
        let directory = fm.homeDirectoryForCurrentUser
            .appendingPathComponent(".kswiftk-plugin-host-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: directory.path)
        return directory
    }

}
#endif
