extension LeanParser {
    static func entryPointArgumentShape(
        _ input: EntryPointArgumentShapeInput
    ) -> ExecutableEntryPointArgumentMode? {
        guard let decision = runWordBatch([input])?.first, decision.accepted else { return nil }
        return decision.takesArguments ? .stringArray : .noArguments
    }
}
