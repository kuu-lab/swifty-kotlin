@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct GenericCInteropValueOwnershipTests {
    @Test(arguments: ["bare", "source", "legacyImported", "importedEmpty",
                      "importedSymbolOnly", "importedTypeOnly", "importedBoth"])
    func rawPointerNominalKeepsCompleteImportedOwnerBounds(mode: String) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        func nominal(_ name: String) -> SymbolID {
            phase.ensureClassSymbol(named: name, in: pkg, symbols: symbols, interner: interner)
        }
        let variable = nominal("CVariable")
        let primitive = nominal("CPrimitiveVar")
        let pointed = nominal("CPointed")
        let pointer = nominal("CPointer")
        let pointerVar = nominal("CPointerVarOf")
        let variableType = nominal("Type")
        let nativePtr = types.make(.classType(ClassType(classSymbol: nominal("NativePtr"))))
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let completeImported = mode.hasPrefix("imported")
        let imported = completeImported || mode == "legacyImported"
        let token = SymbolID(rawValue: DataFlowSemaPhase.syntheticTypeParameterBase)
        let tName = interner.intern("T")
        func genericInterface(_ name: String) -> SymbolID {
            let owner = phase.ensureInterfaceSymbol(named: name, in: pkg, symbols: symbols, interner: interner)
            let binder = symbols.define(kind: .typeParameter, name: tName,
                fqName: pkg + [interner.intern(name), tName], declSite: nil, visibility: .private)
            symbols.setParentSymbol(owner, for: binder)
            types.setNominalTypeParameterSymbols([binder], for: owner)
            return owner
        }
        let marker = genericInterface("Marker")
        let otherMarker = genericInterface("OtherMarker")
        let contracts = [("CFunction", pointed, types.anyType),
                         ("BooleanVarOf", primitive, types.booleanType),
                         ("ByteVarOf", primitive, types.byteType)]
        var owners: [SymbolID] = []
        var sourceBinders: [SymbolID: SymbolID] = [:]
        for (name, parent, bound) in contracts {
            let ownerName = interner.intern(name)
            let path = pkg + [ownerName]
            let owner = symbols.define(kind: .class, name: ownerName, fqName: path,
                declSite: mode == "source" ? range : nil, visibility: .public,
                flags: imported ? [.importedLibrary] : [])
            owners.append(owner)
            if imported {
                symbols.markImportedStdlibSymbol(owner)
                // Independent imported nominal signatures may use the same T0
                // token. Their upper bounds are owner-scoped, not global.
                types.setNominalTypeParameterSymbols([token], for: owner)
                types.setNominalTypeParameterVariances([.invariant], for: owner)
                if completeImported {
                    types.setNominalTypeParameterUpperBounds([[bound]], for: owner)
                    switch mode {
                    case "importedSymbolOnly":
                        symbols.setDirectSupertypes([parent, marker], for: owner)
                        symbols.setSupertypeTypeArgs([.invariant(bound)], for: owner, supertype: marker)
                        // Arguments may arrive before the corresponding edge.
                        types.setNominalSupertypeTypeArgs([.invariant(bound)], for: owner, supertype: marker)
                    case "importedTypeOnly":
                        // A complete decoded alternative should not gain an
                        // invented second direct superclass.
                        types.setNominalDirectSupertypes([marker], for: owner)
                        types.setNominalSupertypeTypeArgs([.invariant(bound)], for: owner, supertype: marker)
                    case "importedBoth":
                        symbols.setDirectSupertypes([parent, marker], for: owner)
                        symbols.setSupertypeTypeArgs([.invariant(bound)], for: owner, supertype: marker)
                        types.setNominalDirectSupertypes([parent, otherMarker], for: owner)
                        types.setNominalSupertypeTypeArgs([.out(bound)], for: owner, supertype: otherMarker)
                    default:
                        break
                    }
                }
            } else if mode == "source" {
                let binder = symbols.define(kind: .typeParameter, name: tName, fqName: path + [tName],
                    declSite: range, visibility: .private)
                symbols.setParentSymbol(owner, for: binder)
                symbols.setTypeParameterUpperBounds([bound], for: binder)
                types.setNominalTypeParameterSymbols([binder], for: owner)
                sourceBinders[owner] = binder
            }
        }
        var previousBinders: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerCInteropVarOfShapes(cinteropPkg: pkg, cPointerVarOfSymbol: pointerVar,
                cFunctionSymbol: owners[0], booleanVarOfSymbol: owners[1], byteVarOfSymbol: owners[2],
                cVariableSymbol: variable, cVariableTypeSymbol: variableType, cPrimitiveVarSymbol: primitive,
                cPointedSymbol: pointed, cPointerSymbol: pointer, nativePtrType: nativePtr,
                symbols: symbols, types: types, interner: interner)
            var binders: [SymbolID] = []
            for ((name, parent, bound), owner) in zip(contracts, owners) {
                let binder = try #require(types.nominalTypeParameterSymbols(for: owner).first)
                binders.append(binder)
                #expect(types.nominalTypeParameterSymbols(for: owner) == [binder])
                #expect(types.nominalTypeParameterVariances(for: owner) == [.invariant])
                let expectedParents: [SymbolID]
                switch mode {
                case "importedSymbolOnly": expectedParents = [parent, marker]
                case "importedTypeOnly": expectedParents = [marker]
                case "importedBoth": expectedParents = [parent, marker, otherMarker]
                default: expectedParents = [parent]
                }
                #expect(symbols.directSupertypes(for: owner) == expectedParents)
                #expect(Set(types.directNominalSupertypes(for: owner)) == Set(expectedParents))
                if expectedParents.contains(marker) {
                    #expect(symbols.supertypeTypeArgs(for: owner, supertype: marker) == [.invariant(bound)])
                    #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: marker) == [.invariant(bound)])
                }
                if expectedParents.contains(otherMarker) {
                    #expect(symbols.supertypeTypeArgs(for: owner, supertype: otherMarker) == [.out(bound)])
                    #expect(types.nominalSupertypeTypeArgs(for: owner, supertype: otherMarker) == [.out(bound)])
                }
                let path = pkg + [interner.intern(name)]
                let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
                let selfType = types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(element)])))
                #expect(symbols.propertyType(for: owner) == selfType)
                if completeImported {
                    #expect(binder == token)
                    #expect(types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
                    #expect(symbols.lookupAll(fqName: path + [tName]).isEmpty)
                } else {
                    #expect(symbols.lookupAll(fqName: path + [tName]) == [binder])
                    #expect(symbols.typeParameterUpperBounds(for: binder) == [bound])
                    if let sourceBinder = sourceBinders[owner] { #expect(binder == sourceBinder) }
                }
                let constructor = try #require(symbols.lookupAll(
                    fqName: path + [interner.intern("<init>")]
                ).first)
                let signature = try #require(symbols.functionSignature(for: constructor))
                #expect(signature.parameterTypes == [nativePtr])
                #expect(signature.returnType == selfType)
                #expect(signature.typeParameterSymbols == [binder])
                #expect(signature.classTypeParameterCount == 1)
            }
            #expect(symbols.typeParameterUpperBounds(for: token).isEmpty)
            #expect(symbols.parentSymbolIfKnown(for: token) == nil)
            if !previousBinders.isEmpty { #expect(previousBinders == binders) }
            previousBinders = binders
        }
    }

    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.BooleanVar
        import kotlinx.cinterop.BooleanVarOf
        import kotlinx.cinterop.ByteVar
        import kotlinx.cinterop.ByteVarOf
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.NativePtr

        fun boolAlias(p: BooleanVar, x: Boolean): Boolean {
            p.value = x
            val ptr: CPointer<BooleanVarOf<Boolean>> = p.ptr
            val raw: NativePtr = p.rawPtr
            return p.value
        }
        fun byteAlias(p: ByteVar, x: Byte): Byte {
            p.value = x
            val ptr: CPointer<ByteVarOf<Byte>> = p.ptr
            val raw: NativePtr = p.rawPtr
            return p.value
        }
        fun <T : Boolean> boolGeneric(p: BooleanVarOf<T>, x: Boolean): Boolean {
            p.value = x
            val ptr: CPointer<BooleanVarOf<T>> = p.ptr
            return p.value
        }
        fun <T : Byte> byteGeneric(p: ByteVarOf<T>, x: Byte): Byte {
            p.value = x
            val ptr: CPointer<ByteVarOf<T>> = p.ptr
            return p.value
        }
        fun boolRaw(raw: NativePtr): BooleanVarOf<Boolean> = BooleanVarOf<Boolean>(raw)
        fun byteRaw(raw: NativePtr): ByteVarOf<Byte> = ByteVarOf<Byte>(raw)
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/GenericPrimitiveVars.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    private func verifyRejectedTypeArguments(bundled: Bool, library: String? = nil) throws {
        let path = "/virtual/generic-cinterop-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.BooleanVarOf
            import kotlinx.cinterop.ByteVarOf
            import kotlinx.cinterop.NativePtr
            fun invalidBool(raw: NativePtr) = BooleanVarOf<Int>(raw)
            fun invalidByte(raw: NativePtr) = ByteVarOf<String>(raw)
            """.utf8))
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND", "KSWIFTK-SEMA-BOUND"],
                "Both out-of-bound type arguments must be rejected independently: \(errors)")
    }

    @Test(arguments: [false, true])
    func bareAndSourceGenericValueAccessors(bundled: Bool) throws {
        let path = "/virtual/generic-cinterop-values.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addFixture(to: ctx) }
        try runToKIR(ctx)
        _ = try verify(ctx, source: bundled, imported: false)
        try verifyRejectedTypeArguments(bundled: bundled)
    }

    @Test
    func partialArtifactPreservesGenericValueAccessors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("GenericValues.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "GenericValues", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let path = "/virtual/generic-cinterop-consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer.ll").path, includeStdlib: false, stdlibLibraryPath: library.path)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        let links = try verify(consumer, source: false, imported: true)
        // The actual producer's owner bounds must reject explicit invalid
        // constructor type arguments through ordinary imported resolution.
        try verifyRejectedTypeArguments(bundled: false, library: library.path)
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for link in links {
            #expect(llvm.split(separator: "\n").contains {
                $0.contains("call ") && ($0.contains("@\(link)(") || $0.contains("@\"\(link)\"("))
            })
        }
    }

    @Test
    func independentImportedPrimitiveBoundsStayWithTheirOwnConstructors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var libraries: [String] = []
        var binderEncodings: [String] = []
        for (name, bound) in [("left", "Boolean"), ("right", "Byte")] {
            let path = directory.appendingPathComponent(name + ".kt").path
            let output = directory.appendingPathComponent(name + ".kklib")
            let producer = makeCompilationContext(inputs: [path], moduleName: name, emit: .library,
                outputPath: output.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: path, contents: Data("""
                package \(name)
                class Bounded<T : \(bound)>(val value: T)
                """.utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("manifest.json"))) as? [String: Any])
            let metadata = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: output.appendingPathComponent(metadata)))
            let record = try #require(records.first { $0.fqName == name + ".Bounded" && $0.kind == .class })
            binderEncodings.append(try #require(record.nominalTypeParameters))
            libraries.append(output.path)
        }
        try #require(binderEncodings.count == 2)
        #expect(binderEncodings[0] == binderEncodings[1], "Independent producers must actually reuse the same metadata binder index: \(binderEncodings)")
        let imports = """
            import left.Bounded as L
            import right.Bounded as R
            """
        for order in [libraries, Array(libraries.reversed())] {
            for (invalid, usage) in [(false, """
                fun l(): L<Boolean> = L<Boolean>(true)
                fun r(): R<Byte> = R<Byte>(1)
                fun ls(x: L<*>): L<*> = x
                fun rs(x: R<out Byte>): R<out Byte> = x
                """), (true, """
                fun l() = L<Int>(1)
                fun r() = R<String>("bad")
                """)] {
                let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let ctx = makeCompilationContext(inputs: [path], searchPaths: order, includeStdlib: false,
                                                 allowDefaultStdlibLibrary: false)
                _ = ctx.sourceManager.addFile(path: path, contents: Data((imports + "\n" + usage).utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                var importedBinders: [SymbolID] = []
                for (name, bound) in [("left", sema.types.booleanType), ("right", sema.types.byteType)] {
                    let owner = try #require(sema.symbols.lookupNominal(fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
                    let binder = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
                    importedBinders.append(binder)
                    let constructors = sema.symbols.lookupAll(fqName: [name, "Bounded", "<init>"].map(ctx.interner.intern)).filter {
                        sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == owner
                    }
                    try #require(constructors.count == 1)
                    let constructor = try #require(constructors.first)
                    let signature = try #require(sema.symbols.functionSignature(for: constructor))
                    #expect(signature.typeParameterSymbols == [binder])
                    #expect(signature.typeParameterUpperBoundsList == [[bound]])
                    #expect(sema.symbols.typeParameterUpperBounds(for: binder).isEmpty)
                }
                #expect(importedBinders.count == 2 && importedBinders[0] == importedBinders[1])
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                if invalid {
                    #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND", "KSWIFTK-SEMA-BOUND"], "\(order): \(errors)")
                } else {
                    #expect(errors.isEmpty, "\(order): \(errors)")
                }
            }
        }
    }

    private func compileBoundFixture(_ source: String, module: String, directory: URL,
                                     searchPaths: [String] = []) throws -> URL {
        let path = directory.appendingPathComponent(module + ".kt").path
        let artifact = directory.appendingPathComponent(module + ".kklib")
        let ctx = makeCompilationContext(inputs: [path], moduleName: module, emit: .library,
            outputPath: artifact.path, searchPaths: searchPaths, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        return artifact
    }

    @Test
    func starProjectedImportedPropertiesKeepTheirActualOwnerBound() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let left = "package left\nclass Bounded<T : Boolean>(val value: T)"
        let right = "package right\nclass Bounded<T : Byte>(val value: T)"
        let leftLibrary = try compileBoundFixture(left, module: "left", directory: directory)
        let rightLibrary = try compileBoundFixture(right, module: "right", directory: directory)

        for (name, bound, opposite, ownSource, ownLibrary) in [
            ("left", "Boolean", "Byte", left, leftLibrary),
            ("right", "Byte", "Boolean", right, rightLibrary),
        ] {
            let modes: [(String, [String], [String])] = [
                ("source single", [ownSource], []),
                ("source both", [left, right], []),
                ("fresh single", [], [ownLibrary.path]),
                ("fresh left/right", [], [leftLibrary.path, rightLibrary.path]),
                ("fresh right/left", [], [rightLibrary.path, leftLibrary.path]),
            ]
            for (surface, providerSources, libraries) in modes {
                for invalid in [false, true] {
                    let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    let sources = providerSources.map { _ in
                        directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    }
                    let usage = """
                        import \(name).Bounded as B
                        fun readStar(x: B<*>): \(invalid ? opposite : bound) = x.value
                        fun readOut(x: B<out \(bound)>): \(bound) = x.value
                        """
                    let ctx = makeCompilationContext(inputs: sources + [path], searchPaths: libraries,
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    for (providerPath, source) in zip(sources, providerSources) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(source.utf8))
                    }
                    _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
                    try runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let owner = try #require(sema.symbols.lookupNominal(
                        fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    let boundType = bound == "Boolean" ? sema.types.booleanType : sema.types.byteType
                    let reads = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
                        let id = ExprID(rawValue: Int32(index))
                        guard let range = ast.arena.exprRange(id),
                              ctx.sourceManager.path(of: range.start.file) == path,
                              let symbol = sema.bindings.identifierSymbol(for: id),
                              sema.symbols.symbol(symbol)?.kind == .property,
                              sema.symbols.parentSymbol(for: symbol) == owner
                        else { return nil }
                        return (id, range)
                    }.sorted { $0.1.start.offset < $1.1.start.offset }
                    try #require(reads.count == 2, "\(surface), \(name): \(reads)")
                    let star = try #require(sema.bindings.exprType(for: reads[0].0))
                    guard case let .typeParam(parameter) = sema.types.kind(of: star),
                          let capture = parameter.capture else {
                        Issue.record("Missing star capture: \(surface), \(name)")
                        continue
                    }
                    #expect(capture.lower == sema.types.nothingType)
                    #expect(capture.upper == boundType, "\(surface), \(name)")
                    #expect(capture.origin?.argumentIndex == 0)
                    #expect(sema.bindings.exprType(for: reads[1].0) == boundType)
                    let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                    if invalid {
                        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0469"], "\(surface): \(errors)")
                        #expect(errors.first?.primaryRange?.contains(reads[0].1) == true)
                    } else {
                        #expect(errors.isEmpty, "\(surface): \(errors)")
                    }
                }
            }
        }
    }

    @Test
    func starProjectedNominalSubtypingKeepsIndependentOwnerBounds() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let left = "package left\nclass Bounded<T : Boolean>(val value: T)"
        let right = "package right\nclass Bounded<T : Byte>(val value: T)"
        let leftLibrary = try compileBoundFixture(left, module: "left", directory: directory)
        let rightLibrary = try compileBoundFixture(right, module: "right", directory: directory)
        for (name, bound, ownSource, ownLibrary) in [("left", "Boolean", left, leftLibrary),
                                                     ("right", "Byte", right, rightLibrary)] {
            let modes: [(String, [String], [String])] = [
                ("source single", [ownSource], []), ("source both", [left, right], []),
                ("fresh single", [], [ownLibrary.path]),
                ("fresh left/right", [], [leftLibrary.path, rightLibrary.path]),
                ("fresh right/left", [], [rightLibrary.path, leftLibrary.path]),
            ]
            for (surface, providerSources, libraries) in modes {
                for invalid in [false, true] {
                    let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    let sources = providerSources.map { _ in
                        directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    }
                    let usage = """
                        import \(name).Bounded as B
                        fun convert(x: B<*>): B<out \(invalid ? "Nothing" : bound)> = x
                        """
                    let ctx = makeCompilationContext(inputs: sources + [path], searchPaths: libraries,
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    for (providerPath, source) in zip(sources, providerSources) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(source.utf8))
                    }
                    _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
                    try runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let owner = try #require(sema.symbols.lookupNominal(
                        fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    let upper = bound == "Boolean" ? sema.types.booleanType : sema.types.byteType
                    let star = sema.types.make(.classType(ClassType(classSymbol: owner, args: [.star])))
                    let out = sema.types.make(.classType(ClassType(classSymbol: owner, args: [.out(upper)])))
                    #expect(sema.types.isSubtype(star, out), "\(surface), \(name)")
                    let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                    #expect(errors.map(\.code) == (invalid ? ["KSWIFTK-SEMA-0469"] : []),
                            "\(surface), \(name): \(errors)")
                }
            }
        }
    }

    @Test
    func starProjectedCallbackReadsUseActualImportedOwnerBound() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let left = """
            package left
            class Bounded<T : Boolean>(val value: T) {
                fun transform(op: (T) -> T): T = op(value)
            }
            """
        let right = """
            package right
            class Bounded<T : Byte>(val value: T) {
                fun transform(op: (T) -> T): T = op(value)
            }
            """
        let leftLibrary = try compileBoundFixture(left, module: "left", directory: directory)
        let rightLibrary = try compileBoundFixture(right, module: "right", directory: directory)
        for (name, bound, literal, ownSource, ownLibrary) in [
            ("left", "Boolean", "true", left, leftLibrary),
            ("right", "Byte", "1.toByte()", right, rightLibrary),
        ] {
            let modes: [(String, [String], [String])] = [
                ("source single", [ownSource], []), ("source both", [left, right], []),
                ("fresh single", [], [ownLibrary.path]),
                ("fresh left/right", [], [leftLibrary.path, rightLibrary.path]),
                ("fresh right/left", [], [rightLibrary.path, leftLibrary.path]),
            ]
            for (surface, providerSources, libraries) in modes {
                for invalid in [false, true] {
                    let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    let sources = providerSources.map { _ in
                        directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    }
                    let star = """
                        import \(name).Bounded as B
                        fun read(x: B<*>): \(bound) = x.transform { \(invalid ? literal : "it") }
                        """
                    let controls = """
                        fun explicitOut(x: B<out \(bound)>): \(bound) = x.transform { it }
                        fun invariant(x: B<\(bound)>): \(bound) = x.transform { \(literal) }
                        """
                    let ctx = makeCompilationContext(inputs: sources + [path], searchPaths: libraries,
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    for (providerPath, source) in zip(sources, providerSources) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(source.utf8))
                    }
                    _ = ctx.sourceManager.addFile(path: path, contents: Data((star + (invalid ? "" : "\n" + controls)).utf8))
                    try runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let owner = try #require(sema.symbols.lookupNominal(
                        fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    let upper = bound == "Boolean" ? sema.types.booleanType : sema.types.byteType
                    let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
                        let id = ExprID(rawValue: Int32(index))
                        guard case let .memberCall(_, member, _, _, range) = ast.arena.expr(id),
                              ctx.interner.resolve(member) == "transform",
                              ctx.sourceManager.path(of: range.start.file) == path
                        else { return nil }
                        return (id, range)
                    }.sorted { $0.1.start.offset < $1.1.start.offset }
                    try #require(calls.count == (invalid ? 1 : 3), "\(surface), \(name)")
                    let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                    #expect(errors.map(\.code) == (invalid ? ["KSWIFTK-SEMA-VAR-OUT"] : []),
                            "\(surface), \(name): \(errors)")
                    for (id, range) in calls {
                        if invalid {
                            #expect(sema.bindings.callBinding(for: id) == nil)
                            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
                            #expect(errors.first?.primaryRange?.contains(range) == true)
                        } else {
                            guard let binding = sema.bindings.callBinding(for: id) else {
                                Issue.record("Missing transform binding: \(surface), \(name), \(range)")
                                continue
                            }
                            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == [name, "Bounded", "transform"].map(ctx.interner.intern))
                            #expect(binding.parameterMapping == [0: 0])
                            #expect(sema.bindings.exprType(for: id) == upper)
                        }
                    }
                }
            }
        }
    }

    @Test
    func contravariantMemberResultsUseActualImportedOwnerBound() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let left = """
            package left
            class Bounded<T : Boolean>(val value: T) {
                fun transform(op: (T) -> T): T = op(value)
            }
            """
        let right = """
            package right
            class Bounded<T : Byte>(val value: T) {
                fun transform(op: (T) -> T): T = op(value)
            }
            """
        let leftLibrary = try compileBoundFixture(left, module: "left", directory: directory)
        let rightLibrary = try compileBoundFixture(right, module: "right", directory: directory)
        for (name, bound, literal, ownSource, ownLibrary) in [
            ("left", "Boolean", "true", left, leftLibrary),
            ("right", "Byte", "1.toByte()", right, rightLibrary),
        ] {
            let modes: [(String, [String], [String])] = [
                ("source single", [ownSource], []), ("source both", [left, right], []),
                ("fresh single", [], [ownLibrary.path]),
                ("fresh left/right", [], [leftLibrary.path, rightLibrary.path]),
                ("fresh right/left", [], [rightLibrary.path, leftLibrary.path]),
            ]
            for (surface, providerSources, libraries) in modes {
                for invalid in [false, true] {
                    let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    let sources = providerSources.map { _ in
                        directory.appendingPathComponent(UUID().uuidString + ".kt").path
                    }
                    let input = """
                        import \(name).Bounded as B
                        fun read(x: B<in \(bound)>): \(invalid ? (bound == "Boolean" ? "Byte" : "Boolean") : bound) = x.transform { it }
                        """
                    let controls = """
                        fun explicitOut(x: B<out \(bound)>): \(bound) = x.transform { it }
                        fun star(x: B<*>): \(bound) = x.transform { it }
                        fun invariant(x: B<\(bound)>): \(bound) = x.transform { \(literal) }
                        """
                    let ctx = makeCompilationContext(inputs: sources + [path], searchPaths: libraries,
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    for (providerPath, source) in zip(sources, providerSources) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(source.utf8))
                    }
                    _ = ctx.sourceManager.addFile(path: path, contents: Data((input + (invalid ? "" : "\n" + controls)).utf8))
                    try runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let owner = try #require(sema.symbols.lookupNominal(
                        fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    let upper = bound == "Boolean" ? sema.types.booleanType : sema.types.byteType
                    let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
                        let id = ExprID(rawValue: Int32(index))
                        guard case let .memberCall(_, member, _, _, range) = ast.arena.expr(id),
                              ctx.interner.resolve(member) == "transform",
                              ctx.sourceManager.path(of: range.start.file) == path
                        else { return nil }
                        return (id, range)
                    }.sorted { $0.1.start.offset < $1.1.start.offset }
                    try #require(calls.count == (invalid ? 1 : 4), "\(surface), \(name)")
                    let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                    #expect(errors.map(\.code) == (invalid ? ["KSWIFTK-SEMA-0469"] : []),
                            "\(surface), \(name): \(errors)")
                    for (id, range) in calls {
                        if invalid { #expect(errors.first?.primaryRange?.contains(range) == true) }
                        guard let binding = sema.bindings.callBinding(for: id) else {
                            Issue.record("Missing transform binding: \(surface), \(name), \(range)")
                            continue
                        }
                        #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == [name, "Bounded", "transform"].map(ctx.interner.intern))
                        #expect(binding.parameterMapping == [0: 0])
                        #expect(sema.bindings.exprType(for: id) == upper)
                    }
                }
            }
        }
    }

    @Test
    func contravariantMemberReadUsesUpperNotWritableLower() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = """
            package openbound
            open class Base
            class Narrow : Base()
            class Container<T : Base>(val value: T) { fun read(): T = value }
            """
        let library = try compileBoundFixture(provider, module: "OpenBound", directory: directory)
        for imported in [false, true] {
            for invalid in [false, true] {
                let providerPath = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let source = """
                    import openbound.*
                    fun result(x: Container<in Narrow>): \(invalid ? "Narrow" : "Base") = x.read()
                    """
                let ctx = makeCompilationContext(inputs: imported ? [path] : [providerPath, path],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
                _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                let ast = try #require(ctx.ast)
                let owner = try #require(sema.symbols.lookupNominal(fqName: ["openbound", "Container"].map(ctx.interner.intern)))
                let upper = try #require(sema.symbols.lookupNominal(fqName: ["openbound", "Base"].map(ctx.interner.intern)))
                let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter { id in
                    guard case let .memberCall(_, member, _, _, range) = ast.arena.expr(id) else { return false }
                    return ctx.sourceManager.path(of: range.start.file) == path && ctx.interner.resolve(member) == "read"
                }
                try #require(calls.count == 1)
                let call = try #require(calls.first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                #expect(binding.parameterMapping.isEmpty)
                #expect(sema.bindings.exprType(for: call) == sema.types.make(.classType(ClassType(classSymbol: upper))))
                #expect(ctx.errorDiagnostics.map(\.code) == (invalid ? ["KSWIFTK-SEMA-0469"] : []))
            }
        }
    }

    @Test
    func nestedStarProjectedPropertiesPreserveEnclosingAndOwnSlots() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = """
            package nested
            class Outer<T : Boolean>(val outer: T) {
                inner class Inner<U : Byte>(val inner: U, val outerValue: T)
            }
            """
        let library = try compileBoundFixture(provider, module: "NestedBounds", directory: directory)
        for imported in [false, true] {
            for invalid in [false, true] {
                let sourcePath = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let usage = """
                    import nested.Outer
                    fun outer(x: Outer<*>.Inner<*>): \(invalid ? "Byte" : "Boolean") = x.outerValue
                    fun inner(x: Outer<*>.Inner<*>): \(invalid ? "Boolean" : "Byte") = x.inner
                    """
                let ctx = makeCompilationContext(inputs: imported ? [path] : [sourcePath, path],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                if !imported { _ = ctx.sourceManager.addFile(path: sourcePath, contents: Data(provider.utf8)) }
                _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                let ast = try #require(ctx.ast)
                let owner = try #require(sema.symbols.lookupNominal(
                    fqName: ["nested", "Outer", "Inner"].map(ctx.interner.intern)))
                let own = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
                let ownType = sema.types.make(.typeParam(TypeParamType(symbol: own)))
                let direct = sema.types.substituteNominalTypeParameters(in: ownType, owner: owner, ownerArgs: [.star])
                #expect(sema.types.capturedReadableUpperBound(of: direct) == sema.types.byteType)
                for (index, name, bound) in [(0, "outerValue", sema.types.booleanType),
                                              (1, "inner", sema.types.byteType)] {
                    let reads = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter { id in
                        guard let range = ast.arena.exprRange(id),
                              ctx.sourceManager.path(of: range.start.file) == path,
                              let symbol = sema.bindings.identifierSymbol(for: id)
                        else { return false }
                        return sema.symbols.parentSymbol(for: symbol) == owner
                            && sema.symbols.symbol(symbol)?.name == ctx.interner.intern(name)
                    }
                    try #require(reads.count == 1)
                    let type = try #require(sema.bindings.exprType(for: reads[0]))
                    guard case let .typeParam(parameter) = sema.types.kind(of: type),
                          let capture = parameter.capture else {
                        Issue.record("Missing nested star capture: \(name)")
                        continue
                    }
                    #expect(capture.lower == sema.types.nothingType)
                    #expect(capture.upper == bound)
                    #expect(capture.origin?.argumentIndex == index)
                }
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.map(\.code) == (invalid ? ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0469"] : []))
            }
        }
    }

    @Test
    func nestedImportedConstructorKeepsEnclosingAndOwnBinderPositions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try compileBoundFixture("""
            package nested
            class Outer<T : Boolean>(val outer: T) {
                inner class Inner<U : Byte>(val inner: U)
            }
            """, module: "NestedBounds", directory: directory)
        for (invalid, usage) in [(false, """
            fun make(outer: Outer<Boolean>): Outer<Boolean>.Inner<Byte> = outer.Inner<Byte>(1)
            """), (true, """
            fun make(outer: Outer<Boolean>) = outer.Inner<String>("bad")
            """)] {
            let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false,
                allowDefaultStdlibLibrary: false)
            _ = ctx.sourceManager.addFile(path: path, contents: Data(("import nested.Outer\n" + usage).utf8))
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let outer = try #require(sema.symbols.lookupNominal(fqName: ["nested", "Outer"].map(ctx.interner.intern)))
            let inner = try #require(sema.symbols.lookupNominal(fqName: ["nested", "Outer", "Inner"].map(ctx.interner.intern)))
            let outerBinder = try #require(sema.types.nominalTypeParameterSymbols(for: outer).first)
            let innerBinder = try #require(sema.types.nominalTypeParameterSymbols(for: inner).first)
            #expect(sema.types.nominalTypeParameterUpperBounds(for: outer) == [[sema.types.booleanType]])
            #expect(sema.types.nominalTypeParameterUpperBounds(for: inner) == [[sema.types.byteType]])
            #expect(sema.types.allTypeParameterSymbols(for: inner) == [outerBinder, innerBinder])
            let constructors = sema.symbols.lookupAll(fqName: ["nested", "Outer", "Inner", "<init>"].map(ctx.interner.intern)).filter {
                sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == inner
            }
            try #require(constructors.count == 1)
            let constructor = try #require(constructors.first)
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            #expect(signature.classTypeParameterCount == 2)
            #expect(signature.typeParameterSymbols == [outerBinder, innerBinder])
            #expect(signature.typeParameterUpperBoundsList.last == [sema.types.byteType])
            #expect(sema.symbols.typeParameterUpperBounds(for: outerBinder).isEmpty)
            #expect(sema.symbols.typeParameterUpperBounds(for: innerBinder).isEmpty)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            if invalid {
                #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND"], "\(errors)")
            } else {
                #expect(errors.isEmpty, "\(errors)")
                #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == constructor })
            }
        }
    }

    @Test
    func absentExternalOwnerBoundRetainsOrdinaryMetadataRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let dependency = try compileBoundFixture("""
            package external
            open class Base
            """, module: "ExternalBound", directory: directory)
        let library = try compileBoundFixture("""
            package recovery
            import external.Base
            class Bounded<T : Base>
            """, module: "RecoveryBound", directory: directory, searchPaths: [dependency.path])
        let path = directory.appendingPathComponent("Consumer.kt").path
        let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import recovery.Bounded
            fun recover() = Bounded<String>()
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ["recovery", "Bounded"].map(ctx.interner.intern)))
        let bounds = try #require(sema.types.nominalTypeParameterUpperBounds(for: owner))
        #expect(bounds == [[sema.types.withNullability(.platformType, for: sema.types.anyType)]])
        let constructors = sema.symbols.lookupAll(fqName: ["recovery", "Bounded", "<init>"].map(ctx.interner.intern)).filter {
            sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == owner
        }
        try #require(constructors.count == 1)
        let constructor = try #require(constructors.first)
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(signature.typeParameterUpperBoundsList == [[]])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0004" })
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == constructor })
    }

    private func verify(_ ctx: CompilationContext, source: Bool, imported: Bool) throws -> [String] {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let nativePtr = try #require(ctx.symbol("kotlinx.cinterop.NativePtr"))
        let nativePtrType = sema.types.make(.classType(ClassType(classSymbol: nativePtr, args: [], nullability: .nonNull)))
        var links: [String] = []
        for (name, bound, prefix, usagePrefix) in [
            ("BooleanVarOf", sema.types.booleanType, "kk_cvar_bool", "bool"),
            ("ByteVarOf", sema.types.byteType, "kk_cvar_byte", "byte"),
        ] {
            let fqName = ["kotlinx", "cinterop", name].map(interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let parameters = sema.types.nominalTypeParameterSymbols(for: owner)
            #expect(parameters.count == 1)
            let parameter = try #require(parameters.first)
            if imported {
                // Imported metadata stores nominal bounds on the owner,
                // rather than on producer-local type-parameter IDs.
                #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
            } else {
                #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [bound])
            }
            let parameterType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            let expectedOwnerType = sema.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(parameterType)], nullability: .nonNull)))
            let constructors = sema.symbols.lookupAll(fqName: fqName + [interner.intern("<init>")]).filter {
                sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.symbol($0)?.visibility == .public
            }
            #expect(constructors.count == 1)
            let constructor = try #require(constructors.first)
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            #expect(signature.parameterTypes == [nativePtrType])
            #expect(signature.returnType == expectedOwnerType)
            let properties = sema.symbols.lookupAll(fqName: fqName + [interner.intern("value")]).filter { sema.symbols.symbol($0)?.kind == .property }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.parentSymbol(for: property) == owner)
            #expect(sema.symbols.propertyType(for: property) == bound)
            #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
            #expect(sema.symbols.isSourceBackedSymbol(property) == (source || imported))
            #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
            if source || imported {
                #expect(sema.symbols.externalLinkName(for: property)?.isEmpty != false)
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
                for (accessor, suffix, argumentCount) in [(getter, "_load", 1), (setter, "_store", 2)] {
                    if source {
                        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == accessor })
                        #expect(function.body.contains { instruction in
                            guard case let .call(_, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                            return interner.resolve(callee) == prefix + suffix && args.count == argumentCount && !canThrow
                        })
                    } else {
                        links.append(try #require(sema.symbols.externalLinkName(for: accessor)))
                        for route in ["Alias", "Generic"] {
                            let user = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == usagePrefix + route })
                            #expect(user.body.contains { instruction in
                                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                                return symbol == accessor && args.count == argumentCount
                            })
                        }
                    }
                }
            } else {
                #expect(sema.symbols.externalLinkName(for: property) == prefix + "_load")
            }
        }
        return links
    }
}
