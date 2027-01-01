
enum KIRExternalLoopJump {
    // Markers encode positive Int32 labels. Preserve Int32.min as a raw local
    // operand so the verifier requires a definition even in inline-only bodies.
    static func marker(for label: Int32) -> Int32 {
        label == .min ? label : -label
    }

    static func label(for marker: Int32) -> Int32? {
        marker < 0 && marker != .min ? -marker : nil
    }

    static func containsExternalJump(in instructions: [KIRInstruction]) -> Bool {
        instructions.contains { instruction in
            guard case let .jump(target) = instruction else { return false }
            return label(for: target) != nil
        }
    }

    static func resolvingTargets(in instructions: [KIRInstruction]) -> [KIRInstruction] {
        var definedLabels: Set<Int32> = []
        var externalJumps: [(index: Int, target: Int32)] = []
        for (index, instruction) in instructions.enumerated() {
            switch instruction {
            case let .label(id):
                definedLabels.insert(id)
            case let .jump(marker):
                if let target = label(for: marker) {
                    externalJumps.append((index, target))
                }
            default:
                break
            }
        }
        var resolved = instructions
        for (index, target) in externalJumps where definedLabels.contains(target) {
            resolved[index] = .jump(target)
        }
        return resolved
    }

    static func remappingTargets(
        in instructions: [KIRInstruction], mapping: [Int32: Int32]
    ) -> [KIRInstruction] {
        instructions.map { instruction in
            guard case let .jump(marker) = instruction,
                  let externalTarget = label(for: marker),
                  let remappedTarget = mapping[externalTarget]
            else { return instruction }
            return .jump(Self.marker(for: remappedTarget))
        }
    }
}

/// `KIRLoweringContext.makeLoopLabel` restarts at 10000 for every function
/// scope, which is safe as long as each lowered stream becomes its own
/// function.  Top-level property initializers break that assumption: each one
/// is lowered under a fresh scope and then all of them are spliced into
/// `main` (see `KIRLoweringDriver.postProcessTopLevelInitializersAndDelegates`).
/// Without relocation, two branching initializers (`val a = if (...) ... `)
/// both define `L10000`, the code generator folds them into one basic block,
/// and the resulting module is malformed IR that crashes LLVM.
enum KIRLabelRelocation {
    static func relocatingLabels(
        of instructions: [KIRInstruction],
        toAvoidCollisionsWith existing: some Sequence<KIRInstruction>
    ) -> [KIRInstruction] {
        relocatingLabels(of: instructions, existingMaxLabelID: maxLabelID(in: existing))
    }

    static func relocatingLabels(
        of instructions: [KIRInstruction],
        existingMaxLabelID: Int32?
    ) -> [KIRInstruction] {
        requireLeanResult(LeanKIRLabelRelocation.relocatingLabels(
            of: instructions, existingMaxLabelID: existingMaxLabelID
        ))
    }

    static func maxLabelID(in instructions: some Sequence<KIRInstruction>) -> Int32? {
        var highest: Int32?
        for instruction in instructions {
            if let labelID = maxLabelID(of: instruction), labelID > (highest ?? Int32.min) {
                highest = labelID
            }
        }
        return highest
    }

    static func maxLabelID(of instruction: KIRInstruction) -> Int32? {
        switch instruction {
        case let .label(id):
            return id
        case let .jump(target):
            return KIRExternalLoopJump.label(for: target) == nil ? target : nil
        case let .jumpIfEqual(_, _, target):
            return target
        case let .jumpIfNotNull(_, target):
            return target
        case let .beginNonLocalReturnScope(_, target, _):
            return target
        default:
            return nil
        }
    }

    static func labelIDs(of instruction: KIRInstruction) -> [Int32] {
        maxLabelID(of: instruction).map { [$0] } ?? []
    }

    static func rewriteLabels(
        of instruction: KIRInstruction,
        mapping: [Int32: Int32]
    ) -> KIRInstruction {
        switch instruction {
        case let .label(id):
            return .label(mapping[id] ?? id)
        case let .jump(target):
            if let externalTarget = KIRExternalLoopJump.label(for: target) {
                return .jump(KIRExternalLoopJump.marker(for: mapping[externalTarget] ?? externalTarget))
            }
            return .jump(mapping[target] ?? target)
        case let .jumpIfEqual(lhs, rhs, target):
            return .jumpIfEqual(lhs: lhs, rhs: rhs, target: mapping[target] ?? target)
        case let .jumpIfNotNull(value, target):
            return .jumpIfNotNull(value: value, target: mapping[target] ?? target)
        case let .beginNonLocalReturnScope(value, target, function):
            return .beginNonLocalReturnScope(value: value, target: mapping[target] ?? target, function: function)
        default:
            return instruction
        }
    }
}

extension KIRLoweringEmitContext {
    mutating func appendRelocatingLabels(contentsOf other: KIRLoweringEmitContext) {
        append(contentsOf: KIRLabelRelocation.relocatingLabels(
            of: other.instructions,
            existingMaxLabelID: maxLabelID
        ))
    }
}
