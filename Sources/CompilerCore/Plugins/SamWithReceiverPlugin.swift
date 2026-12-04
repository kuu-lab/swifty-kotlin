struct SamWithReceiverPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.samWithReceiver"

    func applySemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }

        let symbols = context.symbols
        let interfaces = symbols.allSymbols().filter { $0.kind == .interface }
        guard !interfaces.isEmpty else { return }

        // Annotation lookup materializes imported metadata, so run the shape check first.
        let shapeIndexes = LeanParser.samWithReceiverSelection(
            triggers: nil,
            candidates: interfaces.map { ($0.kind, $0.flags, []) }
        )
        let eligible = shapeIndexes.map { $0.map { interfaces[$0] } } ?? interfaces.filter {
            $0.flags.contains(.funInterface) &&
                !$0.flags.contains(.synthetic) &&
                !$0.flags.contains(.precomputedStdlibSynthetic)
        }
        guard !eligible.isEmpty else { return }

        let annotations = eligible.map { symbols.annotations(for: $0.id).map(\.annotationFQName) }
        let selected = LeanParser.samWithReceiverSelection(
            triggers: triggers.sorted(),
            candidates: zip(eligible, annotations).map { ($0.kind, $0.flags, $1) }
        ) ?? annotations.indices.filter { annotations[$0].contains(where: triggers.contains) }

        context.sema.samWithReceiverInterfaces.formUnion(selected.map { eligible[$0].id })
    }
}
