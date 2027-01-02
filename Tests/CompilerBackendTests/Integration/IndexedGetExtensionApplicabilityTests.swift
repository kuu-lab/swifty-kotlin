import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct IndexedGetExtensionApplicabilityTests {
    @Test
    func projectedMapLookupRejectsUnrelatedKeys() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        for (index, source) in [
            "fun main() { println(mapOf('(' to ')')[1]) }",
            "fun main() { println(mutableMapOf('(' to ')')[\"wrong\"]) }",
        ].enumerated() {
            let input = directory.appendingPathComponent("invalid\(index).kt").path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "InvalidMapKey", inputs: [input],
                outputPath: directory.appendingPathComponent("invalid\(index)").path,
                emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: stdlib
            ))
            #expect(result.exitCode != 0, "Unrelated map key must be rejected: \(source)")
            #expect(result.diagnostics.contains { $0.severity == .error })
        }
    }

    @Test
    func importedUserOperatorRequiresLexicalImport() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("Foreign").path
        try "package foreign\noperator fun List<Int>.get(key: String): Int = 7\n"
            .write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "Foreign", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib
        )))

        for imported in [false, true] {
            let input = directory.appendingPathComponent("consumer\(imported).kt").path
            let output = directory.appendingPathComponent("consumer\(imported)").path
            try ((imported ? "import foreign.get\n" : "") + "fun main() { println(listOf(1)[\"key\"]) }\n")
                .write(toFile: input, atomically: true, encoding: .utf8)
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "Consumer", inputs: [input], outputPath: output, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), stdlibLibraryPath: stdlib
            ))
            if imported {
                try assertCompilationSucceeded(result)
                let execution = try CommandRunner.run(executable: output, arguments: [])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "7\n")
                #expect(execution.stderr.isEmpty)
            } else {
                #expect(result.exitCode != 0, "Unimported operator must not be visible")
                #expect(result.diagnostics.contains { $0.severity == .error })
            }
        }
    }
}

@Suite(.serialized)
struct ToStringExtensionScopeOwnershipTests {
    private static let owner = """
        package owner
        class Holder {
            override fun toString(): String = "owner"
            fun toString(value: Boolean): Boolean = value
        }
        """
    private static let hidden = """
        package hidden
        import owner.Holder
        fun Holder.toString(value: Int): Int = value
        """
    private static let valid = """
        package caller
        import owner.Holder
        import hidden.toString as hiddenFormat
        fun Holder.toString(value: Int): String = "visible"
        fun Holder.toString(value: Boolean): Int = 99
        fun direct(h: Holder): String = h.toString(1)
        fun named(h: Holder): String = h.toString(value=1)
        fun safe(h: Holder?): String? = h?.toString(1)
        fun member(h: Holder): String = h.toString()
        fun trueMember(h: Holder): Boolean = h.toString(true)
        fun alias(h: Holder): Int = h.hiddenFormat(1)
        """
    private static let invalid = """
        package caller
        import owner.Holder
        fun missing(h: Holder): Int = h.toString(1)
        fun missingSafe(h: Holder?): Int? = h?.toString(1)
        """

    @Test
    func sourceUsesOrdinaryVisibleToStringScope() throws {
        let ctx = try semaContext(from: [Self.owner, Self.hidden, Self.valid], includeStdlib: false)
        try checkValid(ctx, imported: false)
        let invalid = try semaContext(from: [Self.owner, Self.hidden, Self.invalid],
            expecting: [.error(atLeast: true)], includeStdlib: false)
        try checkInvalid(invalid)
    }

    @Test(arguments: ["annotation class Marker", "data class Marker(val n: Int)", "value class Marker(val n: Int)"])
    func synthesizedOverridesDoNotDeclarePackageExtensions(declaration: String) throws {
        let ctx = try semaContext(from: [
            "package types\n\(declaration)",
            "package user\nimport types.toString\nfun text(m: types.Marker): String = m.toString()",
        ], expecting: [.error("KSWIFTK-SEMA-UNRESOLVED-IMPORT")])
        let sema = try #require(ctx.sema)
        let call = try #require(try calls(ctx).first)
        let target = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let owner = try #require(ctx.symbol("types.Marker"))
        #expect(sema.symbols.symbol(target)?.flags.contains(.synthetic) == true)
        #expect(sema.symbols.parentSymbol(for: target) == owner)
    }

    @Test
    func importedProjectUsesOrdinaryVisibleToStringScope() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("ToStringScopeProvider.kklib")
        try withTemporaryFile(contents: Self.owner) { owner in
            try withTemporaryFile(contents: Self.hidden) { hidden in
                let options = CompilerOptions(moduleName: "ToStringScopeProvider", inputs: [owner, hidden],
                    outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.valid) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkValid(ctx, imported: true)
        }
        try withTemporaryFile(contents: Self.invalid) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try checkInvalid(ctx)
        }
    }

    @Test(arguments: [false, true])
    func actualBundledToStringOverloadsRemainAvailable(imported: Bool) throws {
        let alias = """
            package custom
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            fun Duration.toString(unit: DurationUnit, decimals: Int): Int = 43
            """
        let source = """
            package probe
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import custom.toString as hiddenFormat

            fun Duration.toString(unit: DurationUnit, decimals: Int): Int = 41
            fun Duration.toString(label: String): Boolean = true
            fun duration(d: Duration): String = d.toString(DurationUnit.SECONDS)
            fun direct(d: Duration): String = d.toString(DurationUnit.SECONDS, 2)
            fun formatted(d: Duration): String = d.toString(unit=DurationUnit.SECONDS, decimals=2)
            fun reversed(d: Duration): String = d.toString(decimals=2, unit=DurationUnit.SECONDS)
            fun safe(d: Duration?): String? = d?.toString(DurationUnit.SECONDS, 2)
            fun local(d: Duration): String {
                fun Duration.toString(unit: DurationUnit, decimals: Int): Int = 42
                return d.toString(DurationUnit.SECONDS, 2)
            }
            fun plain(d: Duration): String = d.toString()
            fun distinct(d: Duration): Boolean = d.toString(label="s")
            fun alias(d: Duration): Int = d.hiddenFormat(DurationUnit.SECONDS, 2)
            fun radix(value: Int): String = value.toString(radix=16)
            fun charset(value: ByteArray): String = value.toString(Charsets.UTF_8)
            """
        let library = imported ? try testStdlibArtifactPath() : nil
        let ctx = try semaContext(from: [alias, source], includeStdlib: !imported, stdlibLibraryPath: library)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlin.time.Duration"))
        #expect(ctx.symbol("kotlin.time.toString") == nil)
        let userCalls = try calls(ctx).filter { id in
            ast.arena.exprRange(id).map { ctx.sourceManager.origin(of: $0.start.file) == .user } == true
        }
        let duration = "kotlin.time.Duration.toString"
        let string = sema.types.stringType
        let expected: [(String, TypeID, [Int: Int])] = [
            (duration, string, [0: 0]),
            (duration, string, [0: 0, 1: 1]),
            (duration, string, [0: 0, 1: 1]),
            (duration, string, [0: 1, 1: 0]),
            (duration, sema.types.makeNullable(string), [0: 0, 1: 1]),
            (duration, string, [0: 0, 1: 1]),
            (duration, string, [:]),
            ("probe.toString", sema.types.booleanType, [0: 0]),
            ("custom.toString", sema.types.intType, [0: 0, 1: 1]),
            ("kotlin.text.toString", string, [0: 0]),
            ("kotlin.text.toString", string, [0: 0]),
        ]
        try #require(userCalls.count == expected.count)
        for (id, (name, result, mapping)) in zip(userCalls, expected) {
            #expect(sema.bindings.exprType(for: id) == result)
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(target.fqName.map(ctx.interner.resolve).joined(separator: ".") == name)
            #expect(binding.parameterMapping == mapping)
            if name == duration {
                #expect(sema.symbols.parentSymbol(for: target.id) == owner)
                #expect(sema.symbols.isImportedStdlibSymbol(target.id) == imported)
                if !mapping.isEmpty {
                    let signature = try #require(sema.symbols.functionSignature(for: target.id))
                    #expect(signature.valueParameterHasDefaultValues == [false, true])
                }
            }
        }
    }

    @Test
    func durationFormattingIsNotAPackageFunction() throws {
        let ctx = try semaContext(from: """
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toString
            import kotlin.time.toString as hiddenFormat
            fun missing(d: Duration) = d.hiddenFormat(DurationUnit.SECONDS, 2)
            fun missingUnit(d: Duration) = d.toString(decimals=2)
            fun wrongUnit(d: Duration) = d.toString(2)
            fun wrongPrecision(d: Duration) = d.toString(DurationUnit.SECONDS, false)
            fun digits(d: Duration) = d.toString(unit=DurationUnit.SECONDS, digits=1)
            fun duplicate(d: Duration) = d.toString(DurationUnit.SECONDS, unit=DurationUnit.SECONDS)
            """, expecting: [.error("KSWIFTK-SEMA-UNRESOLVED-IMPORT", count: 2), .error(atLeast: true)],
            stdlibLibraryPath: try testStdlibArtifactPath())
        let ast = try #require(ctx.ast)
        let references = try calls(ctx)
        try #require(references.count == 6)
        for id in references {
            let range = try #require(ast.arena.exprRange(id))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
        }
    }

    private func calls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        let names = Set(["toString", "hiddenFormat"].map(ctx.interner.intern))
        return ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return names.contains(name) ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }

    private func checkValid(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let calls = try calls(ctx)
        #expect(calls.count == 6)
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) } == [
            sema.types.stringType, sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
            sema.types.stringType, sema.types.booleanType, sema.types.intType,
        ])
        for (index, id) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == (index == 3 ? [:] : [0: 0]))
            #expect(target.fqName.map(ctx.interner.resolve) == (index < 3
                ? ["caller", "toString"] : index < 5 ? ["owner", "Holder", "toString"] : ["hidden", "toString"]))
            #expect(target.flags.contains(.importedLibrary) == (imported && index >= 3))
        }
    }

    private func checkInvalid(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = try calls(ctx)
        #expect(calls.count == 2)
        for id in calls {
            let range = try #require(ast.arena.exprRange(id))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
            if let binding = sema.bindings.callBinding(for: id),
               let symbol = sema.symbols.symbol(binding.chosenCallee) {
                #expect(symbol.fqName.map(ctx.interner.resolve) != ["hidden", "toString"])
            }
        }
    }
}


@Suite
struct EncodingExtensionScopeOwnershipTests {
    private static let names = [
        "encode", "decode", "encodeToByteArray", "encodeIntoByteArray",
        "decodeIntoByteArray", "encodeToAppendable",
    ]

    private static let provider = """
        package hidden
        class Encoder {
        \(names.map { "fun \($0)(input: Int): Int = input" }.joined(separator: "\n"))
        }
        \(names.map { "fun Encoder.\($0)(input: String): String = input" }.joined(separator: "\n"))
        """

    private static func client(visible: Bool) -> String {
        let imports = visible ? names.map { "import hidden.\($0)" }.joined(separator: "\n") : ""
        let functions = names.enumerated().map { index, name in
            """
            fun direct\(index)(e: Encoder): String = e.\(name)(input = "value")
            fun safe\(index)(e: Encoder?): String? = e?.\(name)("value")
            \(visible ? "fun member\(index)(e: Encoder): Int = e.\(name)(1)" : "")
            """
        }.joined(separator: "\n")
        return "package caller\nimport hidden.Encoder\n\(imports)\n\(functions)"
    }

    @Test
    func sourceRequiresOrdinaryVisibleEncodingExtension() throws {
        let valid = try semaContext(from: [Self.provider, Self.client(visible: true)], includeStdlib: false)
        try checkValid(valid, imported: false)
        let invalid = try semaContext(from: [Self.provider, Self.client(visible: false)],
            expecting: [.error(atLeast: true)], includeStdlib: false)
        try checkInvalid(invalid)
    }

    @Test
    func importedProjectRequiresOrdinaryVisibleEncodingExtension() throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = dir.appendingPathComponent("EncodingScopeProvider.kklib")
        try withTemporaryFile(contents: Self.provider) { provider in
            let options = CompilerOptions(moduleName: "EncodingScopeProvider", inputs: [provider],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.client(visible: true)) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkValid(ctx, imported: true)
        }
        try withTemporaryFile(contents: Self.client(visible: false)) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try checkInvalid(ctx)
        }
    }

    private func calls(_ ctx: CompilationContext) throws -> [(ExprID, String)] {
        let ast = try #require(ctx.ast)
        let names = Set(Self.names)
        return ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, String)? in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                let spelling = ctx.interner.resolve(name)
                return names.contains(spelling) ? (ExprID(rawValue: Int32(index)), spelling) : nil
            default: return nil
            }
        }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
    }

    private func checkValid(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let calls = try calls(ctx)
        try #require(calls.count == Self.names.count * 3)
        for (index, call) in calls.enumerated() {
            let (id, name) = call
            let isMember = index % 3 == 2
            let isSafe = index % 3 == 1
            #expect(name == Self.names[index / 3])
            #expect(sema.bindings.exprType(for: id) == (isMember ? sema.types.intType
                : isSafe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            #expect(target.fqName.map(ctx.interner.resolve) == (isMember ? ["hidden", "Encoder", name] : ["hidden", name]))
            #expect(target.flags.contains(.importedLibrary) == imported)
        }
    }

    private func checkInvalid(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = try calls(ctx)
        try #require(calls.count == Self.names.count * 2)
        for (id, name) in calls {
            let range = try #require(ast.arena.exprRange(id))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
            if let binding = sema.bindings.callBinding(for: id),
               let symbol = sema.symbols.symbol(binding.chosenCallee) {
                #expect(symbol.fqName.map(ctx.interner.resolve) != ["hidden", name])
            }
        }
    }
}
