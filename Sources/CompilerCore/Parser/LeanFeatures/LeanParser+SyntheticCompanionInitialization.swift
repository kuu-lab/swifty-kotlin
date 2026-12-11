import Foundation

extension LeanParser {
    struct SyntheticCompanionPlanEntry: Equatable {
        let symbol: SymbolID
        let emitNominalType: Bool
    }

    private enum SyntheticCompanionOwnerKind: UInt64 {
        case ineligible = 0
        case classNominal = 1
        case interface = 2
        case enumClass = 3
    }

    private static func syntheticCompanionSymbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }

    static func referencedSyntheticCompanionPlan(
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> [SyntheticCompanionPlanEntry] {
        var rows: [[UInt64]] = []
        for expression in arena.expressions {
            guard case let .symbolRef(companionSymbol) = expression,
                  let companion = sema.symbols.symbol(companionSymbol)
            else { continue }

            var ownerKind = SyntheticCompanionOwnerKind.ineligible
            var ownerCompanionMatches = false
            if let ownerSymbol = sema.symbols.parentSymbolIfKnown(for: companionSymbol),
               let owner = sema.symbols.symbol(ownerSymbol) {
                switch owner.kind {
                case .class:
                    ownerKind = .classNominal
                case .interface:
                    ownerKind = .interface
                case .enumClass:
                    ownerKind = .enumClass
                default:
                    ownerKind = .ineligible
                }
                ownerCompanionMatches = sema.symbols.companionObjectSymbol(for: ownerSymbol) == companionSymbol
            }

            // Swift string ordering uses canonical composition. Transport the
            // normalized ordering key as one Unicode scalar per word so Lean
            // sorts the same sequence rather than a UTF-8-byte approximation.
            let orderingKey = companion.fqName.map(interner.resolve)
                .joined(separator: ".")
                .precomposedStringWithCanonicalMapping
                .unicodeScalars.map { UInt64($0.value) }
            rows.append([
                syntheticCompanionSymbolWord(companionSymbol),
                companion.kind == .object ? 1 : 0,
                companion.flags.contains(.synthetic) ? 1 : 0,
                companion.flags.contains(.expectDeclaration) ? 1 : 0,
                sema.symbols.externalLinkNameIfKnown(for: companionSymbol) == nil ? 0 : 1,
                ownerKind.rawValue,
                ownerCompanionMatches ? 1 : 0,
                UInt64(orderingKey.count),
            ] + orderingKey)
        }

        var existingGlobals: [UInt64] = []
        var existingNominals: [UInt64] = []
        for declaration in arena.declarations {
            switch declaration {
            case let .global(global):
                existingGlobals.append(syntheticCompanionSymbolWord(global.symbol))
            case let .nominalType(nominal):
                existingNominals.append(syntheticCompanionSymbolWord(nominal.symbol))
            case .function:
                break
            }
        }

        var words: [UInt64] = [UInt64(rows.count)]
        for row in rows {
            words.append(contentsOf: row)
        }
        words.append(UInt64(existingGlobals.count))
        words.append(contentsOf: existingGlobals)
        words.append(UInt64(existingNominals.count))
        words.append(contentsOf: existingNominals)

        guard let result = runScan(SyntheticCompanionInitializationInput(words: words)),
              result.valid == 1,
              result.plan.count % 2 == 0
        else {
            preconditionFailure("Lean synthetic companion initialization planning failed")
        }

        return stride(from: 0, to: result.plan.count, by: 2).map { index in
            let symbolWord = result.plan[index]
            let nominalWord = result.plan[index + 1]
            guard symbolWord <= UInt64(Int32.max), nominalWord <= 1,
                  let rawSymbol = Int32(exactly: symbolWord)
            else {
                preconditionFailure("Lean returned an invalid synthetic companion plan entry")
            }
            return SyntheticCompanionPlanEntry(
                symbol: SymbolID(rawValue: rawSymbol),
                emitNominalType: nominalWord == 1
            )
        }
    }
}
