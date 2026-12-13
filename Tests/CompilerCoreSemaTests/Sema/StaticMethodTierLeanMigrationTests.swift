@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StaticMethodTierLeanMigrationTests {
    private let owner: UInt64 = 42

    private func candidate(
        isFunction: Bool = true,
        parent: UInt64? = 42,
        hasSignature: Bool = true,
        receiverTypeAbsent: Bool = true,
        symbolPresent: Bool = true
    ) -> LeanStaticMethodCandidateFacts {
        LeanStaticMethodCandidateFacts(
            symbolPresent: symbolPresent,
            isFunction: isFunction,
            parentPresent: parent != nil,
            parent: parent ?? 0,
            hasSignature: hasSignature,
            receiverTypeAbsent: receiverTypeAbsent
        )
    }

    @Test
    func candidatePredicateRequiresDirectOwnerSignatureAndNoReceiver() throws {
        let facts = [
            candidate(parent: 7),
            candidate(),
            candidate(receiverTypeAbsent: false),
            candidate(hasSignature: false),
            candidate(isFunction: false),
            candidate(parent: nil),
            candidate(symbolPresent: false),
            candidate(),
        ]
        let plan = try #require(LeanParser.staticMethodCandidatePlan(
            tier: .qualified,
            owner: owner,
            candidates: facts
        ))
        #expect(plan == .candidates([1, 7]))
    }

    @Test
    func emptyQualifiedTierRequestsShortNameLookupOnlyOnce() throws {
        let ineligible = [candidate(parent: 7), candidate(receiverTypeAbsent: false)]
        #expect(try #require(LeanParser.staticMethodCandidatePlan(
            tier: .qualified,
            owner: owner,
            candidates: ineligible
        )) == .shortNameFallback)
        #expect(try #require(LeanParser.staticMethodCandidatePlan(
            tier: .shortName,
            owner: owner,
            candidates: ineligible
        )) == .noCandidates)
        #expect(try #require(LeanParser.staticMethodCandidatePlan(
            tier: .shortName,
            owner: owner,
            candidates: [candidate()]
        )) == .candidates([0]))
    }

    @Test
    func visibilityDiagnosticPrecedesAnyVisibleOverload() throws {
        #expect(try #require(LeanParser.staticMethodVisibilityPlan(
            outcomes: [.visible, .invisible, .visible]
        )) == .diagnoseInvisible(1))
        #expect(try #require(LeanParser.staticMethodVisibilityPlan(
            outcomes: [.elided, .visible, .elided, .visible]
        )) == .resolveVisible([1, 3]))
        #expect(try #require(LeanParser.staticMethodVisibilityPlan(
            outcomes: [.elided, .elided]
        )) == .fallThrough)
    }

    @Test
    func signExtendedSymbolWordsPreserveIdentityAcrossTheBridge() throws {
        let negativeWord = UInt64(bitPattern: Int64(-17))
        #expect(LeanParser.staticMethodSymbolWord(SymbolID(rawValue: -17)) == negativeWord)
        let plan = try #require(LeanParser.staticMethodCandidatePlan(
            tier: .qualified,
            owner: negativeWord,
            candidates: [candidate(parent: negativeWord)]
        ))
        #expect(plan == .candidates([0]))
    }

    @Test
    func noStdlibEnumValuesBindsThroughProductionSema() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun probe() = Direction.values()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let directionName = context.interner.intern("Direction")
        let valuesName = context.interner.intern("values")
        let owner = try #require(sema.symbols.lookup(fqName: [directionName]))
        let valuesSymbol = try #require(sema.symbols.lookupAll(fqName: [directionName, valuesName]).first {
            sema.symbols.parentSymbol(for: $0) == owner
        })
        #expect(sema.symbols.functionSignature(for: valuesSymbol)?.receiverType == nil)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == valuesSymbol })
    }
}
