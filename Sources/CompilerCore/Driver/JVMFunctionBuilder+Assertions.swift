extension JVMFunctionBuilder {
    func kotlinAssertCall(_ args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let binding = program.sema.bindings.callBinding(for: id),
              let symbol = program.sema.symbols.symbol(binding.chosenCallee),
              symbol.fqName == KnownCompilerNames(interner: context.interner).kotlinAssertFQName else { return nil }

        if context.options.assertionsMode == .alwaysDisable {
            return JVMIntrinsicResult(value: nil)
        }

        let selectedMode = context.options.runtimeFlags.reversed().first { $0.hasPrefix("assertions=") }
        if context.options.assertionsMode == .jvm, selectedMode == "assertions=jvm" {
            guard let owner = reference.owner else { throw fail("Missing JVM assertion caller class.", id) }
            let klass = try value(.reference("java/lang/Class", nullable: false))
            instructions.append(.classLiteral(owner, klass))
            guard let enabled = try jdkCall("java/lang/Class", "desiredAssertionStatus", [], .boolean, receiver: klass) else {
                throw fail("Missing JVM assertion status result.", id)
            }
            let end = label()
            instructions.append(.jumpIfFalse(enabled, end))
            guard let result = try inlineCall(args, id: id) else { throw fail("Missing JVM assert inline declaration.", id) }
            mark(end)
            return result
        }

        return try inlineCall(args, id: id)
    }
}
