extension CallTypeChecker {
    private static let jvmSequenceBuilderCandidateWidth = 9

    private static func jvmSequenceBuilderWireValue(_ name: InternedString?) -> UInt64 {
        guard let name else { return 0 }
        return UInt64(UInt32(bitPattern: name.rawValue))
    }

    func jvmSequenceBuilderName(_ name: InternedString?, ctx: TypeInferenceContext, locals: LocalBindings) -> InternedString? {
        let visible = name.map { ctx.filterByVisibility(ctx.cachedScopeLookup($0)).visible } ?? []
        var words: [UInt64] = [UInt64(visible.count)]
        words.reserveCapacity(1 + visible.count * Self.jvmSequenceBuilderCandidateWidth)
        for candidate in visible {
            let symbol = ctx.cachedSymbol(candidate)
            let standard = symbol?.declSite.map {
                driver.sourceManager?.origin(of: $0.start.file) == .residualStdlib
            } == true
            words.append(symbol == nil ? 0 : 1)
            words.append(symbol?.kind == .function ? 1 : 0)
            words.append(standard ? 1 : 0)
            words.append(symbol?.flags.contains(.synthetic) == true ? 1 : 0)
            words.append(Self.jvmSequenceBuilderWireValue(symbol?.name))
            let fqName = symbol?.fqName ?? []
            words.append(UInt64(fqName.count))
            for index in 0 ..< 3 {
                words.append(fqName.indices.contains(index) ? Self.jvmSequenceBuilderWireValue(fqName[index]) : 0)
            }
        }

        let knownNames = KnownCompilerNames(interner: ctx.interner)
        let result = requireLeanResult(LeanParser.jvmSequenceBuilderResolution(
            words: words,
            requiresResolvedLibraryCalls: ctx.sema.requiresResolvedLibraryCalls,
            hasName: name != nil,
            localShadowed: name.map { locals[$0] != nil } ?? false,
            kotlin: Self.jvmSequenceBuilderWireValue(knownNames.kotlin),
            sequences: Self.jvmSequenceBuilderWireValue(knownNames.sequences),
            sequenceName: Self.jvmSequenceBuilderWireValue(knownNames.sequenceFn),
            iteratorName: Self.jvmSequenceBuilderWireValue(knownNames.iterator)
        ))
        switch result.status {
        case 0:
            return nil
        case 1:
            guard let bits = UInt32(exactly: result.name) else {
                preconditionFailure("Lean JVM sequence-builder result does not fit an interned name")
            }
            return InternedString(rawValue: Int32(bitPattern: bits))
        default:
            preconditionFailure("Lean JVM sequence-builder resolution rejected a malformed candidate matrix")
        }
    }
}
