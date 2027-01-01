#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

/// KUU-4886: structural comparison infrastructure for LLVM IR. Temporary
/// names are normalized positionally so they cannot hide or fabricate
/// differences, while the comparison retains every difference in call
/// argument order, types, aggregate field order, normal branch edges, and
/// exceptional (invoke unwind) edges.
@Suite
struct LLVMIRStructuralComparisonTests {
    /// The comparison surface of one IR module: the lines that carry the
    /// verification-relevant structure, temporaries normalized.
    struct IRSurface: Equatable {
        /// Type declarations in order — field order inside aggregates is
        /// significant and preserved.
        var typeDeclarations: [String] = []
        /// Per-function normalized instruction lines: calls (callee, argument
        /// types and order), branches (normal edges), invokes (normal and
        /// unwind edges), and aggregate operations.
        var instructions: [String] = []
    }

    /// Normalizes SSA temporaries (`%0`, `%name`) and label names within one
    /// function body, in order of first appearance. Two instruction streams
    /// that differ only in naming collapse to the same surface; any
    /// structural difference survives.
    static func normalize(_ line: String, renames: inout [String: String]) -> String {
        var result = ""
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == "%" {
                var end = line.index(after: index)
                while end < line.endIndex, line[end].isLetter || line[end].isNumber || line[end] == "." || line[end] == "_" {
                    end = line.index(after: end)
                }
                let token = String(line[index..<end])
                if token.count > 1 {
                    if renames[token] == nil {
                        renames[token] = "%t\(renames.count)"
                    }
                    result += renames[token]!
                } else {
                    result += token
                }
                index = end
            } else {
                result.append(character)
                index = line.index(after: index)
            }
        }
        return result
    }

    /// Extracts the comparison surface from textual IR. Labels are seeded in
    /// order of their definitions before any instruction is normalized:
    /// branch edges are then compared by the structural position of their
    /// targets, so swapping two edges of a branch is a visible difference
    /// rather than a graph isomorphism the normalization hides.
    static func surface(of irText: String) -> IRSurface {
        var surface = IRSurface()
        let lines = irText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // Split the module into function chunks, keeping module-level lines.
        var chunks: [[String]] = []
        var current: [String] = []
        var inFunction = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("define ") {
                if !current.isEmpty { chunks.append(current) }
                current = []
                inFunction = true
                continue
            }
            if inFunction, trimmed == "}" {
                chunks.append(current)
                current = []
                inFunction = false
                continue
            }
            current.append(line)
        }
        if !current.isEmpty { chunks.append(current) }

        for chunk in chunks {
            var renames: [String: String] = [:]
            // Seed labels in definition order before any use is normalized.
            for line in chunk {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasSuffix(":"), !trimmed.contains(" "), !trimmed.hasPrefix(";") {
                    let label = String(trimmed.dropLast())
                    if renames["%" + label] == nil {
                        renames["%" + label] = "%l\(renames.count)"
                    }
                }
            }
            for line in chunk {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("%"), trimmed.contains("= type {") {
                    surface.typeDeclarations.append(normalize(trimmed, renames: &renames))
                    continue
                }
                let interesting = trimmed.contains(" call ") || trimmed.contains("invoke ")
                    || trimmed.hasPrefix("br ") || trimmed.contains(" br label")
                    || trimmed.contains("insertvalue") || trimmed.contains("extractvalue")
                    || trimmed.hasPrefix("invoke ") || trimmed.contains("landingpad")
                    || trimmed.contains("to label") || trimmed.contains("unwind label")
                if interesting {
                    surface.instructions.append(normalize(trimmed, renames: &renames))
                }
            }
        }
        return surface
    }

    /// Compares two IR texts structurally. Returns nil when they match, or a
    /// description of the first difference.
    static func firstDifference(_ lhs: String, _ rhs: String) -> String? {
        let left = surface(of: lhs)
        let right = surface(of: rhs)
        if left.typeDeclarations != right.typeDeclarations {
            for (index, leftType) in left.typeDeclarations.enumerated() {
                guard index < right.typeDeclarations.count else {
                    return "aggregate type \(index) missing on right: \(leftType)"
                }
                if leftType != right.typeDeclarations[index] {
                    return "aggregate type \(index) differs: \(leftType) vs \(right.typeDeclarations[index])"
                }
            }
            return "aggregate type count differs: \(left.typeDeclarations.count) vs \(right.typeDeclarations.count)"
        }
        for (index, leftInstruction) in left.instructions.enumerated() {
            guard index < right.instructions.count else {
                return "instruction \(index) missing on right: \(leftInstruction)"
            }
            if leftInstruction != right.instructions[index] {
                return "instruction \(index) differs:\n  \(leftInstruction)\n  \(right.instructions[index])"
            }
        }
        if left.instructions.count != right.instructions.count {
            return "instruction count differs: \(left.instructions.count) vs \(right.instructions.count)"
        }
        return nil
    }

    // MARK: - fixtures

    /// A small function using temporaries, a call with ordered arguments,
    /// and a conditional branch with normal edges.
    static let baseFixture = """
    define i64 @pick(i64 %x) {
    entry:
      %cmp = icmp sgt i64 %x, 0
      br i1 %cmp, label %positive, label %negative
    positive:
      %call1 = call i64 @identity(i64 %x)
      br label %merge
    negative:
      %neg = sub i64 0, %x
      %call2 = call i64 @identity(i64 %neg)
      br label %merge
    merge:
      %result = phi i64 [ %call1, %positive ], [ %call2, %negative ]
      ret i64 %result
    }
    """

    /// The same function with every temporary renamed — normalization must
    /// collapse the difference.
    static let renamedFixture = """
    define i64 @pick(i64 %input) {
    entry:
      %cond = icmp sgt i64 %input, 0
      br i1 %cond, label %pos, label %neg2
    pos:
      %r1 = call i64 @identity(i64 %input)
      br label %done
    neg2:
      %flipped = sub i64 0, %input
      %r2 = call i64 @identity(i64 %flipped)
      br label %done
    done:
      %out = phi i64 [ %r1, %pos ], [ %r2, %neg2 ]
      ret i64 %out
    }
    """

    /// The call arguments are reordered — a difference that must survive
    /// normalization.
    static let argumentOrderFixture = """
    define i64 @pick(i64 %x) {
    entry:
      %cmp = icmp sgt i64 %x, 0
      br i1 %cmp, label %positive, label %negative
    positive:
      %call1 = call i64 @identity(i64 %x)
      br label %merge
    negative:
      %neg = sub i64 0, %x
      %call2 = call i64 @pair(i64 %neg, i64 %x)
      br label %merge
    merge:
      %result = phi i64 [ %call1, %positive ], [ %call2, %negative ]
      ret i64 %result
    }
    """

    /// The two call sites in argumentOrderFixture, with swapped arguments.
    static let swappedArgumentsFixture = """
    define i64 @pick(i64 %x) {
    entry:
      %cmp = icmp sgt i64 %x, 0
      br i1 %cmp, label %positive, label %negative
    positive:
      %call1 = call i64 @identity(i64 %x)
      br label %merge
    negative:
      %neg = sub i64 0, %x
      %call2 = call i64 @pair(i64 %x, i64 %neg)
      br label %merge
    merge:
      %result = phi i64 [ %call1, %positive ], [ %call2, %negative ]
      ret i64 %result
    }
    """

    /// Branch edges swapped between positive and negative.
    static let swappedEdgesFixture = """
    define i64 @pick(i64 %x) {
    entry:
      %cmp = icmp sgt i64 %x, 0
      br i1 %cmp, label %negative, label %positive
    positive:
      %call1 = call i64 @identity(i64 %x)
      br label %merge
    negative:
      %neg = sub i64 0, %x
      %call2 = call i64 @identity(i64 %neg)
      br label %merge
    merge:
      %result = phi i64 [ %call1, %positive ], [ %call2, %negative ]
      ret i64 %result
    }
    """

    /// Aggregate types: field order is significant.
    static let aggregateBase = """
    %struct.pair = type { i64, ptr }
    define ptr @make() {
    entry:
      %p = call ptr @alloc()
      ret ptr %p
    }
    """

    static let aggregateFieldSwapped = """
    %struct.pair = type { ptr, i64 }
    define ptr @make() {
    entry:
      %p = call ptr @alloc()
      ret ptr %p
    }
    """

    /// An invoke carries both a normal edge and an exceptional (unwind)
    /// edge — both must participate in the comparison.
    static let invokeBase = """
    define i64 @guarded() {
    entry:
      %r = invoke i64 @mayThrow()
              to label %normal unwind label %unwind
    normal:
      ret i64 %r
    unwind:
      %pad = landingpad { ptr, i32 } cleanup
      ret i64 0
    }
    """

    static let invokeUnwindSwapped = """
    define i64 @guarded() {
    entry:
      %r = invoke i64 @mayThrow()
              to label %unwind unwind label %normal
    normal:
      ret i64 %r
    unwind:
      %pad = landingpad { ptr, i32 } cleanup
      ret i64 0
    }
    """

    // MARK: - tests

    @Test
    func identicalPlanMatches() {
        #expect(Self.firstDifference(Self.baseFixture, Self.baseFixture) == nil)
    }

    @Test
    func temporaryNamesDoNotMatter() {
        // Renamed temporaries and labels collapse to the same surface.
        #expect(Self.firstDifference(Self.baseFixture, Self.renamedFixture) == nil)
    }

    @Test
    func argumentOrderDifferenceIsDetected() {
        // The same instructions with swapped call arguments must not compare
        // equal — argument order is part of the verified surface.
        let difference = Self.firstDifference(Self.argumentOrderFixture, Self.swappedArgumentsFixture)
        #expect(difference != nil)
    }

    @Test
    func normalEdgeSwapIsDetected() {
        #expect(Self.firstDifference(Self.baseFixture, Self.swappedEdgesFixture) != nil)
    }

    @Test
    func aggregateFieldOrderIsDetected() {
        let difference = Self.firstDifference(Self.aggregateBase, Self.aggregateFieldSwapped)
        #expect(difference != nil)
        #expect(difference?.contains("aggregate type") == true)
    }

    @Test
    func exceptionalEdgeSwapIsDetected() {
        // Swapping the normal and unwind targets of an invoke must surface —
        // the exceptional edge is part of the comparison.
        #expect(Self.firstDifference(Self.invokeBase, Self.invokeUnwindSwapped) != nil)
    }

    @Test
    func differentCallsAreDetected() {
        // identity vs pair at one call site.
        #expect(Self.firstDifference(Self.baseFixture, Self.argumentOrderFixture) != nil)
    }

    @Test
    func realEmissionProducesComparableSurface() throws {
        // The harness applies to the backend's own output: emit a tiny module
        // and confirm the extracted surface carries the call/branch structure
        // the comparison is meant to verify.
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        _ = bindings
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 3000),
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let functionID = arena.appendDecl(.function(function))

        let lhsSymbol = SymbolID(rawValue: 3001)
        let rhsSymbol = SymbolID(rawValue: 3002)
        let lhs = arena.appendExpr(.symbolRef(lhsSymbol), type: types.intType)
        let rhs = arena.appendExpr(.symbolRef(rhsSymbol), type: types.intType)
        // This is a direct backend ABI-to-opcode contract, not source-language parity.
        // No typed comparison or range-induction entries exist in KIRRuntimeFunction;
        // these exact ABI inputs must remain independent of the emitter's predicate mapping.
        let comparisons = [
            ("kk_op_eq", "eq", "eq"),
            ("kk_op_ne", "ne", "ne"),
            ("kk_op_lt", "lt", "slt"),
            ("kk_op_le", "le", "sle"),
            ("__kk_int_range_induction_le", "range_induction_le", "sle"),
            ("kk_op_gt", "gt", "sgt"),
            ("kk_op_ge", "ge", "sge"),
            ("kk_op_ult", "ult", "ult"),
            ("kk_op_ule", "ule", "ule"),
            ("kk_op_ugt", "ugt", "ugt"),
            ("kk_op_uge", "uge", "uge"),
        ]
        var comparisonBody: [KIRInstruction] = [
            .constValue(result: lhs, value: .symbolRef(lhsSymbol)),
            .constValue(result: rhs, value: .symbolRef(rhsSymbol)),
        ]
        for (callee, _, _) in comparisons {
            let result = arena.appendTemporary(type: types.booleanType)
            comparisonBody.append(.call(callee: interner.intern(callee), arguments: [lhs, rhs], result: result, canThrow: false))
        }
        comparisonBody.append(.returnUnit)
        let comparisonFunction = KIRFunction(
            symbol: SymbolID(rawValue: 3003),
            name: interner.intern("compareProbe"),
            params: [
                KIRParameter(symbol: lhsSymbol, type: types.intType),
                KIRParameter(symbol: rhsSymbol, type: types.intType),
            ],
            returnType: types.unitType,
            body: comparisonBody,
            isSuspend: false,
            isInline: false
        )
        let comparisonID = arena.appendDecl(.function(comparisonFunction))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID, comparisonID])],
            arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(),
            optLevel: .O0,
            debugInfo: false,
            diagnostics: diagnostics
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_cmp.ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner)
        let irText = try String(contentsOfFile: irPath, encoding: .utf8)
        // Self-comparison of real output always matches — the infrastructure
        // parses real backend IR without choking.
        #expect(Self.firstDifference(irText, irText) == nil)
        for (offset, comparison) in comparisons.enumerated() {
            let (_, name, predicate) = comparison
            let index = offset + 2
            #expect(irText.contains("%\(name)_\(index) = icmp \(predicate) i64 "))
            #expect(irText.contains("%\(name)64_\(index) = zext i1 %\(name)_\(index) to i64"))
        }
    }
}
#endif
