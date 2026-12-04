
final class NormalizeBlocksPass: LoweringPass {
    static let name = "NormalizeBlocks"
    static let requiredStage: KIRStage = .tailrecLowered
    static let producedStage: KIRStage = .desugared

    func shouldRun(module: KIRModule, ctx _: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        return !module.features.isDisjoint(with: [.hasBeginEndBlock, .hasNonTerminatedFunction])
    }

    func run(module: KIRModule, ctx _: KIRContext) throws {
        module.arena.transformFunctions { function in
            var updated = function
            let hasBlockMarkers = function.body.contains { instruction in
                switch instruction {
                case .beginBlock, .endBlock: return true
                default: return false
                }
            }
            let endsInReturn: Bool
            if let last = function.body.last {
                switch last {
                case .returnUnit, .returnValue:
                    endsInReturn = true
                default:
                    endsInReturn = false
                }
            } else {
                endsInReturn = false
            }
            let needsLocationRepair = function.instructionLocations.count != function.body.count
            guard hasBlockMarkers || !endsInReturn || needsLocationRepair else {
                return updated
            }
            let kinds = function.body.map { instruction -> UInt8 in
                switch instruction {
                case .beginBlock: 0
                case .endBlock: 1
                case .returnUnit: 2
                case .returnValue: 3
                default: 4
                }
            }
            let plan = requireLeanResult(LeanBlockNormalizationPlanner.plan(kinds: kinds))
            var normalizedBody: [KIRInstruction] = []
            var normalizedLocations: [SourceRange?] = []
            normalizedBody.reserveCapacity(plan.count)
            normalizedLocations.reserveCapacity(plan.count)
            for entry in plan {
                if entry == 0 {
                    normalizedBody.append(.returnUnit)
                    normalizedLocations.append(nil)
                } else {
                    let sourceIndex = entry - 1
                    normalizedBody.append(function.body[sourceIndex])
                    normalizedLocations.append(
                        sourceIndex < function.instructionLocations.count
                            ? function.instructionLocations[sourceIndex]
                            : nil
                    )
                }
            }
            updated.replaceBody(normalizedBody, locations: normalizedLocations)
            return updated
        }
        module.recordLowering(Self.name)
    }
}
