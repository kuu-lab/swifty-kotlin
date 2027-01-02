@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropGenericPtrSourceOwnershipTests {
    private func addFixture(
        to ctx: CompilationContext, authored: Bool,
        replacement: ((String) -> String)? = nil, origin: SourceOrigin = .bundledStdlib
    ) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let annotation = try #require(sources.first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotation.path, contents: annotation.contents, origin: .bundledStdlib)
        if authored {
            let source = try #require(sources.first { $0.path.hasSuffix("/cinterop/VariablePointer.kt") })
            let contents = replacement.map { Data($0(String(decoding: source.contents, as: UTF8.self)).utf8) }
                ?? source.contents
            _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: origin)
        }
    }

    private func addGenericVarFixtures(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/cinterop/GenericPrimitiveVars.kt", "/cinterop/CPointerVarOf.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    private func genericVarUsage(scope: String) -> String {
        let importLine = switch scope {
        case "explicit": "import kotlinx.cinterop.ptr"
        case "wildcard": "import kotlinx.cinterop.*"
        case "alias": "import kotlinx.cinterop.ptr as typedPtr"
        default: ""
        }
        let member = scope == "alias" ? "typedPtr" : "ptr"
        return """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.BooleanVar
            import kotlinx.cinterop.BooleanVarOf
            import kotlinx.cinterop.ByteVar
            import kotlinx.cinterop.ByteVarOf
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.CPointerVarOf
            import kotlinx.cinterop.IntVar
            \(importLine)
            fun bool(v: BooleanVar): CPointer<BooleanVar> = v.\(member)
            fun byte(v: ByteVar): CPointer<ByteVar> = v.\(member)
            fun pointer(v: CPointerVarOf<CPointer<IntVar>>): CPointer<CPointerVarOf<CPointer<IntVar>>> = v.\(member)
            fun <T : Boolean> genericBool(v: BooleanVarOf<T>): CPointer<BooleanVarOf<T>> = v.\(member)
            fun <T : Byte> genericByte(v: ByteVarOf<T>): CPointer<ByteVarOf<T>> = v.\(member)
            fun <P : CPointer<*>> genericPointer(v: CPointerVarOf<P>): CPointer<CPointerVarOf<P>> = v.\(member)
            fun safe(v: ByteVar?): CPointer<ByteVar>? = v?.\(member)
            fun ByteVar.implicit(): CPointer<ByteVar> = \(member)
            """
    }

    private func usage(scope: String) -> String {
        let spelling = scope == "alias" ? "typedPtr" : "ptr"
        let importLine = switch scope {
        case "explicit": "import kotlinx.cinterop.ptr"
        case "wildcard": "import kotlinx.cinterop.*"
        case "alias": "import kotlinx.cinterop.ptr as typedPtr"
        default: ""
        }
        let concrete = """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CVariable
            import kotlinx.cinterop.CStructVar
            import kotlinx.cinterop.CEnumVar
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            \(importLine)
            fun base(v: CVariable): CPointer<CVariable> = v.\(spelling)
            fun struct(v: CStructVar): CPointer<CStructVar> = v.\(spelling)
            fun enumValue(v: CEnumVar): CPointer<CEnumVar> = v.\(spelling)
            fun int(v: IntVar): CPointer<IntVar> = v.\(spelling)
            fun reference(): (IntVar) -> CPointer<IntVar> = IntVar::\(spelling)
            """
        if scope == "none" {
            return concrete + "\n" + """
                fun safe(v: IntVar?): CPointer<IntVar>? = v?.ptr
                fun IntVar.implicit(): CPointer<IntVar> = ptr
                """
        }
        return concrete + "\n" + """
            class StructChild : CStructVar()
            class EnumChild : CEnumVar()
            fun <T : CVariable> generic(v: T): CPointer<T> = v.\(spelling)
            fun <T : CStructVar> structGeneric(v: T): CPointer<T> = v.\(spelling)
            fun structChild(v: StructChild): CPointer<StructChild> = v.\(spelling)
            fun enumChild(v: EnumChild): CPointer<EnumChild> = v.\(spelling)
            fun <T : CVariable> safe(v: T?): CPointer<T>? = v?.\(spelling)
            fun <T : CVariable> T.implicit(): CPointer<T> = \(spelling)
            """
    }

    private func producer(
        at artifact: URL, authored: Bool, sourceNominal: Bool = false, genericVars: Bool = false
    ) throws -> [MetadataRecord] {
        let ctx = makeCompilationContext(
            inputs: [], moduleName: "PtrOwnership", emit: .library, outputPath: artifact.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
        )
        try addFixture(to: ctx, authored: authored)
        if genericVars { try addGenericVarFixtures(to: ctx) }
        if sourceNominal { addRealNominalFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        return MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadataPath)))
    }

    private func chosen(
        _ expression: ExprID, in sema: SemaModule
    ) -> SymbolID? {
        guard let selected = sema.bindings.identifierSymbol(for: expression)
            ?? sema.bindings.extensionPropertyGetterCalls[expression]?.chosenCallee
            ?? sema.bindings.callBinding(for: expression)?.chosenCallee
            ?? sema.bindings.callableReferenceBinding(for: expression)?.chosenCallee
        else { return nil }
        if sema.symbols.symbol(selected)?.kind == .property { return selected }
        return sema.symbols.accessorOwnerProperty(for: selected) ?? sema.symbols.parentSymbol(for: selected)
    }

    @Test(arguments: [false, true], ["explicit", "wildcard", "alias", "none"])
    func actualSourceAndFreshArtifactRespectLexicalPropertyOwnership(imported: Bool, scope: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("CurrentPtr.kklib")
        if imported {
            let records = try producer(at: artifact, authored: true)
            let property = try #require(records.first { $0.fqName == "kotlinx.cinterop.ptr" && $0.kind == .property })
            #expect(property.externalLinkName == "kk_cvar_ptr")
            let binder = try #require(property.propertyReceiverTypeSignature)
            #expect(property.typeSignature == "Lkotlinx.cinterop.CPointer<\(binder)>;")
            #expect(property.typeParameterUpperBoundsSignatures == [["Lkotlinx.cinterop.CVariable;"]])
            #expect(property.annotations.contains { $0.annotationFQName == "kotlin.internal.KsSymbolName" })
            for (owner, offset) in [("CVariable", 3), ("CStructVar", 4), ("CEnumVar", 4)] {
                let nominal = try #require(records.first { $0.fqName == "kotlinx.cinterop." + owner && $0.kind == .class })
                let compatibility = try #require(records.first {
                    $0.fqName == "kotlinx.cinterop." + owner + ".ptr" && $0.kind == .property
                })
                #expect(nominal.fieldOffsets?.contains(owner + ".ptr@" + String(offset)) == true)
                #expect(compatibility.externalLinkName == "kk_cvar_ptr")
                #expect(compatibility.annotations.isEmpty)
            }
        }
        let path = "/virtual/scoped-ptr.kt"
        let controlPath = "/virtual/ordinary-member-control.kt"
        let ctx = makeCompilationContext(inputs: [path, controlPath], emit: .llvmIR,
            outputPath: directory.appendingPathComponent("consumer.ll").path, includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { try addFixture(to: ctx, authored: true) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage(scope: scope).utf8))
        _ = ctx.sourceManager.addFile(path: controlPath, contents: Data("""
            package controls
            class Box { val ptr: Int = 7 }
            val <T : Any> T.ptr: String get() = "extension"
            fun real(v: Box): Int = v.ptr
            fun reference(): (Box) -> Int = Box::ptr
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ordinary = try #require(ctx.symbol("kotlinx.cinterop.ptr"))
        let boxMember = try #require(ctx.symbol("controls.Box.ptr"))
        for owner in ["CVariable", "CStructVar", "CEnumVar", "IntVar"] {
            let legacy = try #require(ctx.symbol("kotlinx.cinterop." + owner + ".ptr"))
            #expect(sema.linkedPropertyCompatibilityReplacements[legacy] == ordinary)
        }
        let spelling = scope == "alias" ? "typedPtr" : "ptr"
        var count = 0
        var controlCount = 0
        for index in ast.arena.exprs.indices {
            let expression = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch ast.arena.expr(expression) {
            case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                name = member
            case let .nameRef(member, _), let .callableRef(_, member, _):
                name = member
            default: continue
            }
            guard let range = ast.arena.exprRange(expression) else { continue }
            let filePath = ctx.sourceManager.path(of: range.start.file)
            if filePath == controlPath, ctx.interner.resolve(name) == "ptr" {
                #expect(chosen(expression, in: sema) == boxMember)
                controlCount += 1
            } else if filePath == path, ctx.interner.resolve(name) == spelling {
                let property = try #require(chosen(expression, in: sema))
                if scope == "none" {
                    #expect(sema.linkedPropertyCompatibilityReplacements[property] == ordinary)
                } else {
                    #expect(property == ordinary)
                }
                count += 1
            }
        }
        #expect(controlCount == 2)
        #expect(count == (scope == "none" ? 7 : 11))
        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
        #expect(llvm.split(separator: "\n").contains { $0.contains("call") && $0.contains("@kk_cvar_ptr(") })
    }

    @Test(arguments: [false, true])
    func bareAndLegacyArtifactRetainConcretePointerCompatibility(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("LegacyPtr.kklib")
        if imported {
            let records = try producer(at: artifact, authored: false)
            #expect(!records.contains { $0.fqName == "kotlinx.cinterop.ptr" && $0.kind == .property })
        }
        let path = "/virtual/legacy-ptr.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage(scope: "none").utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        #expect(sema.linkedPropertyCompatibilityReplacements.isEmpty)
        let kir = try #require(ctx.kir)
        for name in ["base", "struct", "enumValue", "int"] {
            let function = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.contains {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "kk_cvar_ptr" && args.count == 1
            })
        }
    }

    @Test(arguments: [false, true], ["explicit", "wildcard", "alias", "none"])
    func genericVarPtrKeepsExactPointeeAndLexicalOwner(imported: Bool, scope: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("GenericVarPtr.kklib")
        let owners = ["BooleanVarOf", "ByteVarOf", "CPointerVarOf"]
        if imported {
            let records = try producer(at: artifact, authored: true, genericVars: true)
            for owner in owners {
                let fqName = "kotlinx.cinterop." + owner
                let nominal = try #require(records.first { $0.fqName == fqName && $0.kind == .class })
                let compatibility = try #require(records.first { $0.fqName == fqName + ".ptr" && $0.kind == .property })
                #expect(nominal.fieldOffsets?.contains(owner + ".ptr@") == true)
                #expect(compatibility.externalLinkName == "kk_cvar_ptr")
                #expect(compatibility.annotations.isEmpty)
                #expect(compatibility.typeSignature?.contains("Lkotlinx.cinterop." + owner + "<") == true)
            }
            #expect(records.filter { $0.fqName == "kotlinx.cinterop.ptr" && $0.kind == .property }.count == 1)
        }
        let path = "/virtual/scoped-generic-var-ptr.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("generic.ll").path, includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported {
            try addFixture(to: ctx, authored: true)
            try addGenericVarFixtures(to: ctx)
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(genericVarUsage(scope: scope).utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ordinary = try #require(ctx.symbol("kotlinx.cinterop.ptr"))
        for owner in owners {
            let legacy = try #require(ctx.symbol("kotlinx.cinterop." + owner + ".ptr"))
            #expect(sema.linkedPropertyCompatibilityReplacements[legacy] == ordinary)
        }
        var count = 0
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch ast.arena.expr(expr) {
            case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                name = member
            case let .nameRef(member, _), let .callableRef(_, member, _): name = member
            default: continue
            }
            guard let range = ast.arena.exprRange(expr), ctx.sourceManager.path(of: range.start.file) == path,
                  ctx.interner.resolve(name) == (scope == "alias" ? "typedPtr" : "ptr") else { continue }
            let property = try #require(chosen(expr, in: sema))
            if scope == "none" {
                #expect(sema.linkedPropertyCompatibilityReplacements[property] == ordinary)
            } else {
                #expect(property == ordinary)
            }
            count += 1
        }
        #expect(count == 8)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let authoredGetter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: ordinary))
        for name in ["bool", "byte", "pointer", "genericBool", "genericByte", "genericPointer"] {
            let function = try findKIRFunction(named: name, in: kir, interner: ctx.interner)
            #expect(function.body.contains {
                guard case let .call(symbol, callee, args, _, _, _, _, _) = $0 else { return false }
                guard args.count == 1 else { return false }
                if !imported && scope != "none" {
                    return symbol == authoredGetter
                }
                let effectiveLink = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                return effectiveLink == "kk_cvar_ptr"
            })
        }
        try CodegenPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let llvm = try String(contentsOfFile: try #require(ctx.generatedLLVMIRPath), encoding: .utf8)
        let runtimeCalls = llvm.split(separator: "\n").filter { $0.contains("call") && $0.contains("@kk_cvar_ptr(") }
        #expect(!runtimeCalls.isEmpty)
        #expect(runtimeCalls.allSatisfy { line in
            guard let start = line.range(of: "@kk_cvar_ptr(")?.upperBound, let end = line[start...].firstIndex(of: ")") else { return false }
            let operands = line[start..<end]
            return operands.hasPrefix("i64 ") && !operands.contains(",")
        })
    }

    private func addRealNominalFixture(to ctx: CompilationContext) {
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlinx/cinterop/OrdinaryNominalPtrControl.kt", contents: Data("""
            @file:OptIn(ExperimentalForeignApi::class)
            package kotlinx.cinterop
            import kotlin.internal.KsSymbolName
            public abstract class CVariable : CPointed() {
                @KsSymbolName("kk_cvar_ptr")
                public external val ptr: CPointer<CVariable>
            }
            """.utf8), origin: .bundledStdlib)
    }

    @Test(arguments: [false, true])
    func authoredSameLinkNominalMemberKeepsOrdinaryPrecedence(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("RealMember.kklib")
        if imported {
            let records = try producer(at: artifact, authored: true, sourceNominal: true)
            let record = try #require(records.first { $0.fqName == "kotlinx.cinterop.CVariable.ptr" && $0.kind == .property })
            #expect(record.annotations.contains { $0.annotationFQName == "kotlin.internal.KsSymbolName" })
        }
        let path = "/virtual/real-nominal-ptr.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported {
            try addFixture(to: ctx, authored: true)
            addRealNominalFixture(to: ctx)
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CVariable
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.ptr
            fun base(v: CVariable): CPointer<CVariable> = v.ptr
            """.utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("kotlinx.cinterop.CVariable.ptr"))
        #expect(sema.linkedPropertyCompatibilityReplacements[property] == nil)
        let ast = try #require(ctx.ast)
        let use = try #require(memberCallExprIDs(named: "ptr", in: ast, interner: ctx.interner).first)
        #expect(chosen(use, in: sema) == property)
    }

    @Test(arguments: [false, true])
    func replacementRequiresConsistentExplicitGetterLink(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("PtrGetterAuthority.kklib")
        if imported { _ = try producer(at: artifact, authored: true) }
        let path = "/virtual/ptr-getter-authority.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { try addFixture(to: ctx, authored: true) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CVariable
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.ptr
            fun read(v: CVariable): CPointer<CVariable> = v.ptr
            """.utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("kotlinx.cinterop.ptr"))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let originalSignature = try #require(sema.symbols.functionSignature(for: getter))
        let owners = ["CVariable", "CStructVar", "CEnumVar", "IntVar"]
        let legacy = try owners.map { try #require(ctx.symbol("kotlinx.cinterop.\($0).ptr")) }
        #expect(legacy.allSatisfy { sema.linkedPropertyCompatibilityReplacements[$0] == property })
        let phase = DataFlowSemaPhase()
        // Isolate the registrar's decision. Consumers can restore an explicit
        // getter link separately from the property link via imported metadata.
        // Do not lower or execute the deliberately differing link.
        for link in ["", "kk_cvar_ptr", "ordinary_ptr_getter"] {
            sema.symbols.setExternalLinkName(link, for: getter)
            sema.linkedPropertyCompatibilityReplacements.removeAll()
            phase.registerCInteropPtrCompatibilityReplacements(
                sema: sema, sourceManager: ctx.sourceManager, interner: ctx.interner
            )
            if link == "ordinary_ptr_getter" {
                #expect(sema.linkedPropertyCompatibilityReplacements.isEmpty)
            } else {
                #expect(legacy.allSatisfy { sema.linkedPropertyCompatibilityReplacements[$0] == property })
            }
            #expect(sema.symbols.externalLinkName(for: property) == "kk_cvar_ptr")
            #expect(sema.symbols.functionSignature(for: getter) == originalSignature)
        }
    }

    @Test(arguments: ["wrongBound", "wrongLink", "user"])
    func ineligibleReplacementDoesNotRetireConcreteLegacyMember(mode: String) throws {
        let path = "/virtual/wrong-ptr-contract.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        try addFixture(to: ctx, authored: true, replacement: { source in
            switch mode {
            case "wrongBound": source.replacingOccurrences(of: "T : CVariable", with: "T : CStructVar")
            case "wrongLink": source.replacingOccurrences(of: "kk_cvar_ptr", with: "kk_cvar_raw_ptr")
            default: source
            }
        }, origin: mode == "user" ? .user : .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CVariable
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.ptr
            fun concrete(v: CVariable): CPointer<CVariable> = v.ptr
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        #expect(sema.linkedPropertyCompatibilityReplacements.isEmpty)
        if mode == "user" {
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0007" })
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "ptr", in: ast, interner: ctx.interner).first)
        let legacy = try #require(ctx.symbol("kotlinx.cinterop.CVariable.ptr"))
        #expect(chosen(call, in: sema) == legacy)
    }

    @Test(arguments: [false, true], ["BooleanVar", "ByteVar", "BooleanVarOf<Boolean>"])
    func genericVarAliasUnboundReference(imported: Bool, receiver: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("VarAlias.kklib")
        func addVars(_ ctx: CompilationContext) throws {
            try addFixture(to: ctx, authored: true)
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let source = try #require(sources.first { $0.path.hasSuffix("/cinterop/GenericPrimitiveVars.kt") })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        if imported {
            let ctx = makeCompilationContext(inputs: [], moduleName: "VarAlias", emit: .library, outputPath: artifact.path,
                includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addVars(ctx)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError)
            try CodegenPhase().run(ctx)
        }
        let path = "/virtual/var-alias-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? artifact.path : nil, allowDefaultStdlibLibrary: false)
        if !imported { try addVars(ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun ref(): (\(receiver)) -> CPointer<\(receiver)> = \(receiver)::ptr
            """.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expression = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        let property = try #require(ctx.symbol("kotlinx.cinterop.ptr"))
        #expect(chosen(expression, in: sema) == property)
        let binding = try #require(sema.bindings.callableReferenceBinding(for: expression))
        #expect(binding.chosenCallee == sema.symbols.extensionPropertyGetterAccessor(for: property))
        guard case let .callableRef(receiverExpr?, _, _) = ast.arena.expr(expression) else {
            Issue.record("Expected explicit classifier receiver")
            return
        }
        let resolved = try #require(sema.bindings.exprType(for: receiverExpr))
        #expect(binding.substitutedTypeArguments == [resolved])
        guard case let .classType(type) = sema.types.kind(of: resolved) else {
            Issue.record("Expected specialized CInterop variable owner")
            return
        }
        let byte = receiver == "ByteVar"
        #expect(type.classSymbol == ctx.symbol(byte ? "kotlinx.cinterop.ByteVarOf" : "kotlinx.cinterop.BooleanVarOf"))
        #expect(type.args == [.invariant(byte ? sema.types.byteType : sema.types.booleanType)])
    }
}
