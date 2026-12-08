#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

#if canImport(Dispatch)
import Dispatch
#endif
import Testing
@testable import CompilerTestSupport

// MARK: - KUU-809: nominal layout synthesis bounds for untrusted supertype graphs
//
// `.kklib` metadata is attacker-controlled input: `superFq=` records become
// `directSupertypes` edges verbatim, and `LayoutSynthesis` used to walk them
// with a recursive DFS that spent one native stack frame per inheritance
// level. These tests pin the replacement: an explicit worklist with an
// inheritance-depth limit and a library-wide nominal-type cap, where cycles
// and over-limit graphs surface as validation errors instead of stack
// exhaustion.
@Suite
struct LayoutSynthesisInheritanceLimitTests {

    // MARK: - Unit-level traversal bounds

    /// A chain longer than the depth limit is refused with a single
    /// SUPER-DEPTH error and no stack growth — the DFS runs on an explicit
    /// worklist, so this is exercised on a thin (512 KiB) caller stack to make
    /// a regression observable as a crash rather than a wrong result.
    @Test
    func testChainBeyondDepthLimitIsRejectedWithoutStackGrowth() throws {
        let fixture = NominalChainFixture(classCount: 64)
        fixture.chainSupertypes()

        let diagnostics = DiagnosticEngine()
        try runOnThinStack {
            DataFlowSemaPhase().synthesizeNominalLayouts(
                symbols: fixture.symbols,
                types: fixture.types,
                interner: fixture.interner,
                diagnostics: diagnostics,
                maxInheritanceDepth: 8,
                maxTypeCount: 1_000
            )
        }

        let depthErrors = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUPER-DEPTH" }
        #expect(depthErrors.count == 1)
        #expect(depthErrors.first?.severity == .error)
        // Refusing the deep edge does not drop the node itself: every class
        // still receives a layout once its own root is processed.
        for symbol in fixture.classSymbols {
            #expect(fixture.symbols.nominalLayout(for: symbol) != nil)
        }
    }

    /// A chain at exactly the depth limit is processed to completion in the
    /// deterministic base-first order (each superclass's layout exists before
    /// its subclass is synthesized, so inherited fields accumulate).
    @Test
    func testChainAtExactlyDepthLimitProcessesDeterministically() throws {
        let depth = 8
        let fixture = NominalChainFixture(classCount: depth)
        fixture.chainSupertypes()
        fixture.addFieldPerClass()

        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().synthesizeNominalLayouts(
            symbols: fixture.symbols,
            types: fixture.types,
            interner: fixture.interner,
            diagnostics: diagnostics,
            maxInheritanceDepth: depth,
            maxTypeCount: 1_000
        )

        #expect(diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        for (index, symbol) in fixture.classSymbols.enumerated() {
            let layout = try #require(fixture.symbols.nominalLayout(for: symbol))
            if index == fixture.classSymbols.count - 1 {
                #expect(layout.superClass == nil)
            } else {
                #expect(layout.superClass == fixture.classSymbols[index + 1])
                // One own field per level plus the inherited suffix: the leaf
                // only reaches this count if every base was laid out first.
                #expect(layout.instanceFieldCount == fixture.classSymbols.count - index)
            }
        }
    }

    /// A supertype cycle is rejected as a validation error (once per
    /// re-entered node) instead of being silently tolerated.
    @Test
    func testCyclicSupertypesEmitDiagnostic() throws {
        let fixture = NominalChainFixture(classCount: 2)
        let a = fixture.classSymbols[0]
        let b = fixture.classSymbols[1]
        fixture.symbols.setDirectSupertypes([b], for: a)
        fixture.symbols.setDirectSupertypes([a], for: b)

        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().synthesizeNominalLayouts(
            symbols: fixture.symbols,
            types: fixture.types,
            interner: fixture.interner,
            diagnostics: diagnostics
        )

        let cycleErrors = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUPER-CYCLE" }
        #expect(cycleErrors.count == 1)
        #expect(cycleErrors.first?.severity == .error)
        #expect(fixture.symbols.nominalLayout(for: a) != nil)
        #expect(fixture.symbols.nominalLayout(for: b) != nil)
    }

    /// A diamond (`D : B, C`; `B, C : A`) must process the shared base once:
    /// the leaf's inherited field count includes `A`'s fields exactly once and
    /// no diagnostic is emitted.
    @Test
    func testDiamondSupertypesProcessSharedBaseOnce() throws {
        let fixture = NominalChainFixture(classCount: 4)
        // Order the leaf first so its DFS meets the shared base twice within
        // a single descent: D : B, C with B : A and C : A.
        let d = fixture.classSymbols[0]
        let b = fixture.classSymbols[1]
        let c = fixture.classSymbols[2]
        let a = fixture.classSymbols[3]
        fixture.symbols.setDirectSupertypes([a], for: b)
        fixture.symbols.setDirectSupertypes([a], for: c)
        fixture.symbols.setDirectSupertypes([b, c], for: d)
        fixture.addFieldPerClass()

        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().synthesizeNominalLayouts(
            symbols: fixture.symbols,
            types: fixture.types,
            interner: fixture.interner,
            diagnostics: diagnostics
        )

        #expect(diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        for symbol in fixture.classSymbols {
            #expect(fixture.symbols.nominalLayout(for: symbol) != nil)
        }
        let dLayout = try #require(fixture.symbols.nominalLayout(for: d))
        // D's superclass is B (lowest raw ID of the non-interface supers), so
        // its fields are A.f + B.f + D.f. If the diamond re-processed A, the
        // shared base's contribution would be counted twice.
        #expect(dLayout.instanceFieldCount == 3)
    }

    /// The library-wide nominal-type cap stops the traversal once the bound
    /// is hit and reports it once.
    @Test
    func testNominalTypeCountBeyondLimitIsRejected() throws {
        let fixture = NominalChainFixture(classCount: 6)

        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().synthesizeNominalLayouts(
            symbols: fixture.symbols,
            types: fixture.types,
            interner: fixture.interner,
            diagnostics: diagnostics,
            maxInheritanceDepth: 16,
            maxTypeCount: 3
        )

        let countErrors = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUPER-COUNT" }
        #expect(countErrors.count == 1)
        #expect(countErrors.first?.severity == .error)
    }

    // MARK: - End-to-end through .kklib metadata

    /// The full attack path: a crafted `.kklib` whose `superFq` records form a
    /// chain deeper than `maxNominalLayoutInheritanceDepth`. Compilation must
    /// reject it with the depth diagnostic rather than exhausting the stack —
    /// 1100 classes comfortably exceed the recursive DFS's headroom on the
    /// thin stacks tests run under.
    @Test
    func testKklibInheritanceChainOverDepthLimitIsRejected() throws {
        let depth = DataFlowSemaPhase.maxNominalLayoutInheritanceDepth + 76
        // Emit the leaf first: SymbolIDs are assigned in record order and the
        // DFS starts from the lowest raw ID, so `N0` (the deepest subclass,
        // whose super chain is the full depth) must be defined first for the
        // descent to exceed the limit.
        var lines = ["symbols=\(depth)"]
        for index in 0 ..< depth {
            let supertype = index == depth - 1 ? "" : " superFq=evil.N\(index + 1)"
            lines.append("class _ fq=evil.N\(index) schema=v1\(supertype)")
        }
        let metadata = lines.joined(separator: "\n") + "\n"

        try withKklibDirectory(moduleName: "EvilDeep", metadata: metadata) { libDirPath in
            try withTemporaryFile(contents: "fun main() = 0") { path in
                let ctx = makeCompilationContext(
                    inputs: [path],
                    moduleName: "EvilDeepApp",
                    emit: .kirDump,
                    searchPaths: [libDirPath]
                )
                try runSema(ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-SUPER-DEPTH", in: ctx)
            }
        }
    }

    /// A `.kklib` with a 2-cycle (`A : B`, `B : A`) reports the cycle instead
    /// of silently tolerating it.
    @Test
    func testKklibCyclicSupertypesAreRejected() throws {
        let metadata = """
        symbols=2
        class _ fq=evil.A schema=v1 superFq=evil.B
        class _ fq=evil.B schema=v1 superFq=evil.A
        """

        try withKklibDirectory(moduleName: "EvilCycle", metadata: metadata) { libDirPath in
            try withTemporaryFile(contents: "fun main() = 0") { path in
                let ctx = makeCompilationContext(
                    inputs: [path],
                    moduleName: "EvilCycleApp",
                    emit: .kirDump,
                    searchPaths: [libDirPath]
                )
                try runSema(ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-SUPER-CYCLE", in: ctx)
            }
        }
    }

    // MARK: - Fixtures

    /// A bare `SymbolTable` populated with `classCount` classes `lib.N0…`,
    /// so tests exercise `synthesizeNominalLayouts` directly with small,
    /// injected limits instead of paying for a full metadata import.
    private final class NominalChainFixture {
        let interner: StringInterner
        let symbols: SymbolTable
        let types = TypeSystem()
        let classSymbols: [SymbolID]

        init(classCount: Int) {
            let interner = StringInterner()
            let symbols = SymbolTable()
            self.interner = interner
            self.symbols = symbols
            self.classSymbols = (0 ..< classCount).map { index in
                let name = interner.intern("N\(index)")
                return symbols.define(
                    kind: .class,
                    name: name,
                    fqName: [interner.intern("lib"), name],
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic, .importedLibrary]
                )
            }
        }

        /// `N_i : N_{i+1}` — `classSymbols[0]` is the leaf, so the first
        /// nominal visited by `synthesizeNominalLayouts` descends the entire
        /// chain in a single DFS rather than meeting already-finished bases.
        func chainSupertypes() {
            for index in classSymbols.indices.dropLast() {
                symbols.setDirectSupertypes([classSymbols[index + 1]], for: classSymbols[index])
            }
        }

        /// Give every class one stored field so `instanceFieldCount` exposes
        /// whether bases were laid out first.
        func addFieldPerClass() {
            let lib = interner.intern("lib")
            for index in classSymbols.indices {
                let className = interner.intern("N\(index)")
                let fieldName = interner.intern("f")
                let field = symbols.define(
                    kind: .field,
                    name: fieldName,
                    fqName: [lib, className, fieldName],
                    declSite: nil,
                    visibility: .public
                )
                symbols.setParentSymbol(classSymbols[index], for: field)
            }
        }
    }

    /// Writes a minimal manifest.json + hand-authored metadata.bin into a
    /// temporary `.kklib` directory (same shape as the manifest tests in
    /// `LibMetadataImportIntegrationTests`).
    private func withKklibDirectory(
        moduleName: String,
        metadata: String,
        body: (String) throws -> Void
    ) throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        defer { try? fm.removeItem(at: libDir) }
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "\(moduleName)",
          "metadata": "metadata.bin"
        }
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        try body(libDir.path)
    }

    /// Runs `body` on a 512 KiB stack — the same budget Swift Testing pool
    /// threads get, per `TypeCheckSemaPhaseLargeStackRegressionTests` — so a
    /// recursive traversal would fault instead of reporting diagnostics.
    private func runOnThinStack(_ body: @escaping () throws -> Void) throws {
        let box = ThinStackWorkBox(body)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.run()
            done.signal()
        }
        thread.stackSize = 512 << 10
        thread.start()
        done.wait()
        try box.result!.get()
    }

    private final class ThinStackWorkBox: @unchecked Sendable {
        let body: () throws -> Void
        var result: Result<Void, any Error>?

        init(_ body: @escaping () throws -> Void) {
            self.body = body
        }

        func run() {
            result = Result(catching: body)
        }
    }
}

@Suite("Sema.LayoutKeySlotsLeanMigration")
struct LayoutKeySlotsLeanMigrationTests {
    private typealias ReferencePair = (key: String, slot: Int)
    private typealias ReferenceWarning = (entry: String, reason: LeanParser.LayoutKeySlotWarningReason)

    private func referenceParse(_ token: String, separator: Character = ",") -> (pairs: [ReferencePair], warnings: [ReferenceWarning]) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], []) }
        var pairs: [ReferencePair] = []
        var warnings: [ReferenceWarning] = []
        for rawEntry in trimmed.split(separator: separator, omittingEmptySubsequences: true) {
            let entry = String(rawEntry)
            guard let separatorIndex = entry.lastIndex(of: "@") else {
                warnings.append((entry, .missingAt))
                continue
            }
            guard separatorIndex < entry.index(before: entry.endIndex) else {
                warnings.append((entry, .trailingAt))
                continue
            }
            guard let slot = Int(entry[entry.index(after: separatorIndex)...]) else {
                warnings.append((entry, .integerConversion))
                continue
            }
            let key = String(entry[..<separatorIndex])
            guard !key.isEmpty else {
                warnings.append((entry, .emptyKey))
                continue
            }
            pairs.append((key, slot))
        }
        return (pairs, warnings)
    }

    private func leanParse(_ token: String, separator: UInt8 = 0x2C) throws -> (pairs: [ReferencePair], warnings: [ReferenceWarning]) {
        let bytes = Array(token.utf8)
        let plan = try #require(LeanParser.parseLayoutKeySlots(bytes, separator: separator))
        func slice(_ start: Int, _ end: Int) -> String {
            String(decoding: bytes[start ..< end], as: UTF8.self)
        }
        return (
            plan.pairs.map { (slice($0.keyStart, $0.keyEnd), $0.slot) },
            plan.warnings.map { (slice($0.entryStart, $0.entryEnd), $0.reason) }
        )
    }

    @Test
    func keySlotParsingMatchesLegacyOrderAndRecovery() throws {
        let inputs = [
            "", "a@1", "a@1,b@2", "a@x@3", "a@-2", "a@+2", "a@-0",
            "a@9223372036854775807", "a@-9223372036854775808",
            "a@9223372036854775808", "a@-9223372036854775809",
            "@1", "@x", "a@", "a", "bad,a@2", ",a@2,,", " a@2\t",
            "\u{2028}a@3\u{3000}", "bad,a@-2,b@x,c@3", "a@ 1", "a@1 ",
        ]
        for token in inputs {
            let expected = referenceParse(token)
            let actual = try leanParse(token)
            #expect(actual.pairs.map { [$0.key, String($0.slot)] } == expected.pairs.map { [$0.key, String($0.slot)] })
            #expect(actual.warnings.map { [$0.entry, String($0.reason.rawValue)] } == expected.warnings.map { [$0.entry, String($0.reason.rawValue)] })
        }
        let piped = try leanParse("a@1|b@2", separator: 0x7C)
        #expect(piped.pairs.map(\.key) == ["a", "b"])
        #expect(piped.pairs.map(\.slot) == [1, 2])
    }

    @Test
    func fieldAndInterfaceImportsUsePairsAndReportWarningKinds() throws {
        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let owner = ["owner", "Type"].map(interner.intern)

        let fields = phase.parseImportedFieldOffsets(
            token: "broken,com.example.value@-2,@4,com.example.ok@5",
            diagnostics: diagnostics,
            metadataPath: "metadata.bin",
            ownerFQName: owner,
            interner: interner
        )
        #expect(fields.map { $0.fqName.map(interner.resolve).joined(separator: ".") } == [
            "com.example.value", "com.example.ok",
        ])
        #expect(fields.map(\.offset) == [-2, 5])

        let interfaces = phase.parseImportedITableSlots(
            token: "com.example.I@7,alsoBroken,com.example.J@9223372036854775807",
            diagnostics: diagnostics,
            metadataPath: "metadata.bin",
            ownerFQName: owner,
            interner: interner
        )
        #expect(interfaces.map { $0.fqName.map(interner.resolve).joined(separator: ".") } == [
            "com.example.I", "com.example.J",
        ])
        #expect(interfaces.map(\.slot) == [7, Int.max])

        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
        #expect(warnings.count == 3)
        #expect(warnings[0].message.contains("broken (owner.Type)"))
        #expect(warnings[1].message.contains("@4"))
        #expect(!warnings[1].message.contains("(owner.Type)"))
        #expect(warnings[2].message.contains("alsoBroken (owner.Type)"))
    }
}

extension LayoutSynthesisInheritanceLimitTests {
    @Test
    func leanOrderPreservesMixedGraphVisitAndDiagnosticOrder() throws {
        // 0 depends on 1 and 2. The 0–1 cycle must not reverse the other edges.
        // 3 is a shared parent, and the input repeats the back edge and root.
        let graph: [[Int32]] = [[1, 2], [0, 0, 3], [3], [], [4]]
        var events: [String] = []
        let order = try #require(LeanParser.nominalLayoutOrder(
            roots: [0, 4, 0, 1, 2, 3].map { SymbolID(rawValue: $0) },
            maxDepth: 10, maxTypes: 10,
            parents: { node in
                events.append("parents \(node.rawValue)")
                return graph[Int(node.rawValue)].map { SymbolID(rawValue: $0) }
            },
            report: { issue, target in events.append("\(issue) \(target.rawValue)") }
        ))

        #expect(order.map(\.rawValue) == [3, 1, 2, 0, 4])
        #expect(events == ["parents 0", "parents 1", "cycle 0", "parents 3", "parents 2", "parents 4", "cycle 4"])
    }

    @Test
    func leanOrderDoesNotLoadRejectedParents() throws {
        let graph: [[Int32]] = [[1, 2], [3, 4], [], [], []]
        var events: [String] = []
        let order = try #require(LeanParser.nominalLayoutOrder(
            roots: [0, 1, 2, 3, 4].map { SymbolID(rawValue: $0) },
            maxDepth: 2, maxTypes: 2,
            parents: { node in
                events.append("parents \(node.rawValue)")
                return graph[Int(node.rawValue)].map { SymbolID(rawValue: $0) }
            },
            report: { issue, target in events.append("\(issue) \(target.rawValue)") }
        ))

        #expect(order.map(\.rawValue) == [1, 0])
        #expect(events == ["parents 0", "parents 1", "depth 3", "count 2"])
    }
}
#endif
