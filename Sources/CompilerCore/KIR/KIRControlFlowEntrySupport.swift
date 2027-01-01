public final class BuildKIRPhase: CompilerPhase {
    public static let name = "BuildKIR"

    public init() {}

    public func run(_ ctx: CompilationContext) throws {
        guard let ast = ctx.ast, let sema = ctx.sema else {
            throw CompilerPipelineError.invalidInput("Sema phase did not run.")
        }
        guard sema.skippedBundledBodies.isEmpty else {
            throw CompilerPipelineError.invalidInput(
                "Bundled bodies were not type-checked; KIR needs a context made with checkBundledBodies: true."
            )
        }

        // Lowering recurses with large frames; run it on a big-stack thread so
        // it cannot overflow the 512 KiB cooperative-pool stacks under
        // `swift test --parallel` (flaky SIGBUS / signal 10).
        let work = LoweringWork(ctx: ctx, ast: ast, sema: sema)
        let module = try LargeStackExecutor.run {
            try work.run()
        }

        let hasFunction = module.arena.declarations.contains { declaration in
            if case .function = declaration { return true }
            return false
        }
        if !hasFunction, !ctx.diagnostics.hasError {
            ctx.diagnostics.warning(
                "KSWIFTK-KIR-0001",
                "No function declarations found.",
                range: nil
            )
        }
        ctx.storeKIR(module)
    }
}

private final class LoweringWork: @unchecked Sendable {
    let ctx: CompilationContext
    let ast: ASTModule
    let sema: SemaModule

    init(ctx: CompilationContext, ast: ASTModule, sema: SemaModule) {
        self.ctx = ctx
        self.ast = ast
        self.sema = sema
    }

    func run() throws -> KIRModule {
        // Bind the compiler-owned array operator here rather than exposing
        // the native/Wasm runtime symbol to Sema. Generic calls, safe calls,
        // and callable references use the same target and throw channel.
        for symbol in sema.symbols.allSymbols() where symbol.flags.contains(.arrayReadIntrinsic) {
            sema.symbols.setExternalLinkName("kk_array_get", for: symbol.id)
        }
        let loweringCtx = KIRLoweringContext(sourceManager: ctx.sourceManager)
        let driver = KIRLoweringDriver(ctx: loweringCtx)
        return driver.lowerModule(ast: ast, sema: sema, compilationCtx: ctx)
    }
}

extension ControlFlowLowerer {
    func materializeConditionalCallableValue(
        sourceExprID: ExprID,
        value: KIRExprID,
        expectedType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        guard let expectedType,
              driver.ctx.callableValueInfo(for: value) != nil
        else {
            return value
        }

        let normalizedType = sema.types.makeNonNullable(expectedType)
        let functionType: FunctionType
        if case let .functionType(function) = sema.types.kind(of: normalizedType) {
            functionType = function
        } else if let nominalFunctionType = sema.types.nominalFunctionType(for: normalizedType) {
            functionType = nominalFunctionType
        } else {
            return value
        }

        return driver.callLowerer.materializeFunctionValueArgument(
            loweredArgID: value,
            argExprID: sourceExprID,
            functionType: functionType,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }
}

final class ControlFlowLowerer {
    unowned let driver: KIRLoweringDriver

    init(driver: KIRLoweringDriver) {
        self.driver = driver
    }

    func isTerminatedExpr(_ exprID: KIRExprID, arena: KIRArena, sema: SemaModule) -> Bool {
        arena.exprType(exprID) == sema.types.nothingType
    }
}

public enum ExecutableEntryPointSelector {
    public static func firstFileLevelSymbol(
        ast: ASTModule,
        bindings: BindingTable,
        arena: KIRArena,
        interner: StringInterner,
        symbols: SymbolTable?,
        entryPointFQName: String?
    ) -> SymbolID? {
        let explicitBytes = Array((entryPointFQName ?? "").utf8)
        var bytes: [UInt8] = []
        var candidateSymbols: [SymbolID?] = []

        func appendLengthPrefixed(_ value: [UInt8], isExplicitName: Bool = false) {
            guard value.count < 65536 else {
                if isExplicitName {
                    preconditionFailure("Entry-point name is too large for the Lean encoding")
                }
                preconditionFailure("Entry-point candidate name is too large for the Lean encoding")
            }
            bytes.append(UInt8(value.count & 0xff))
            bytes.append(UInt8((value.count >> 8) & 0xff))
            bytes.append(contentsOf: value)
        }

        appendLengthPrefixed(explicitBytes, isExplicitName: true)

        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                guard case let .funDecl(funDecl)? = ast.arena.decl(declID) else { continue }
                let symbol = bindings.declSymbols[declID]
                let function = symbol.flatMap { arena.function(for: $0) }
                var flags: UInt8 = 0
                if funDecl.isScriptEntryPoint { flags |= 1 }
                if symbol != nil { flags |= 2 }
                if function != nil { flags |= 4 }
                bytes.append(flags)
                let nameBytes = function.map { Array(interner.resolve($0.name).utf8) } ?? []
                let fqNameBytes = symbol.flatMap {
                    symbols?.symbol($0).map { Array($0.fqName.map(interner.resolve).joined(separator: ".").utf8) }
                } ?? []
                appendLengthPrefixed(nameBytes)
                appendLengthPrefixed(fqNameBytes)
                candidateSymbols.append(symbol)
            }
        }

        let decision = requireLeanResult(LeanParser.entryPointSelection(
            bytes: bytes,
            hasExplicit: entryPointFQName != nil,
            candidateCount: candidateSymbols.count
        ))
        guard let index = decision else { return nil }
        guard candidateSymbols.indices.contains(index), let symbol = candidateSymbols[index] else {
            preconditionFailure("Lean entry-point selection returned an invalid candidate")
        }
        return symbol
    }

}

public enum ExecutableEntryPointArgumentMode: Equatable, Sendable {
    case noArguments
    case stringArray
}

public enum ExecutableEntryPointSignaturePlanner {
    private enum ArrayProjection: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case unavailable = 4
    }

    public static func resolveMode(
        function: KIRFunction,
        signature: FunctionSignature?,
        interner: StringInterner,
        symbols: SymbolTable?,
        types: TypeSystem?
    ) -> ExecutableEntryPointArgumentMode? {
        var parameterIsKotlinArray = false
        var arrayIsNonNull = false
        var arrayArgumentCount: UInt64 = 0
        var arrayProjection = ArrayProjection.unavailable
        var arrayElementIsString = false

        if function.params.count == 1,
           let parameter = function.params.first,
           let types,
           case let .classType(arrayType) = types.kind(of: parameter.type) {
            if let symbols, let symbol = symbols.symbol(arrayType.classSymbol) {
                parameterIsKotlinArray = symbol.fqName == KnownCompilerNames(interner: interner).kotlinArrayFQName
            }
            arrayIsNonNull = arrayType.nullability == .nonNull
            arrayArgumentCount = UInt64(arrayType.args.count)
            if arrayType.args.count == 1 {
                let elementType: TypeID?
                switch arrayType.args[0] {
                case let .invariant(type):
                    arrayProjection = .invariant
                    elementType = type
                case let .out(type):
                    arrayProjection = .out
                    elementType = type
                case let .in(type):
                    arrayProjection = .in
                    elementType = type
                case .star:
                    arrayProjection = .star
                    elementType = nil
                }
                arrayElementIsString = elementType == types.stringType
            }
        }

        return LeanParser.entryPointArgumentShape(EntryPointArgumentShapeInput(
            parameterCount: UInt64(function.params.count),
            hasSignature: signature != nil,
            hasReceiver: signature?.receiverType != nil,
            hasContextReceivers: !(signature?.contextReceiverTypes.isEmpty ?? true),
            hasTypeParameters: !(signature?.typeParameterSymbols.isEmpty ?? true),
            isSuspend: signature?.isSuspend ?? false,
            parameterIsKotlinArray: parameterIsKotlinArray,
            arrayIsNonNull: arrayIsNonNull,
            arrayArgumentCount: arrayArgumentCount,
            arrayProjection: arrayProjection.rawValue,
            arrayElementIsString: arrayElementIsString
        ))
    }
}

enum LeanKIRLabelRelocation {
    private static func encodeRow(of instruction: KIRInstruction) -> (kind: UInt64, target: Int32)? {
        switch instruction {
        case let .label(id): return (0, id)
        // Lean's unbounded Int can negate Int32.min. Send this operand as a
        // plain target so it relocates together with its local definition.
        case let .jump(target): return (target == .min ? 2 : 1, target)
        case let .jumpIfEqual(_, _, target): return (2, target)
        case let .jumpIfNotNull(_, target): return (2, target)
        case let .beginNonLocalReturnScope(_, target, _): return (2, target)
        default: return nil
        }
    }

    private static func replacingTarget(
        of instruction: KIRInstruction, with newTarget: Int32
    ) -> KIRInstruction {
        switch instruction {
        case .label: return .label(newTarget)
        case .jump: return .jump(newTarget)
        case let .jumpIfEqual(lhs, rhs, _):
            return .jumpIfEqual(lhs: lhs, rhs: rhs, target: newTarget)
        case let .jumpIfNotNull(value, _):
            return .jumpIfNotNull(value: value, target: newTarget)
        case let .beginNonLocalReturnScope(value, _, function):
            return .beginNonLocalReturnScope(value: value, target: newTarget, function: function)
        default: return instruction
        }
    }

    static func relocatingLabels(
        of instructions: [KIRInstruction],
        existingMaxLabelID: Int32?
    ) -> [KIRInstruction]? {
        var rows: [UInt64] = []
        var rowIndices: [Int] = []
        rows.reserveCapacity(instructions.count)
        for (index, instruction) in instructions.enumerated() {
            guard let (kind, target) = encodeRow(of: instruction) else { continue }
            rowIndices.append(index)
            rows.append(kind)
            rows.append(UInt64(UInt32(bitPattern: target)))
        }
        guard let targets = LeanParser.kirRelocatedLabelTargets(
            rows: rows,
            hasExistingMax: existingMaxLabelID != nil,
            existingMaxBits: UInt64(UInt32(bitPattern: existingMaxLabelID ?? 0)),
            rowCount: rowIndices.count
        ) else { return nil }
        var output = instructions
        for (position, instructionIndex) in rowIndices.enumerated() {
            let newTarget = Int32(bitPattern: UInt32(truncatingIfNeeded: targets[position]))
            output[instructionIndex] = replacingTarget(of: output[instructionIndex], with: newTarget)
        }
        return output
    }
}

enum LeanKIRLabelVerifier {
    static func leanFailureIndices(in body: [KIRInstruction], inlineOnly: Bool, limit: Int) -> [Int]? {
        guard limit > 0 else { return [] }
        var input: [UInt64] = [inlineOnly ? 1 : 0, UInt64(limit)]
        for (index, instruction) in body.enumerated() {
            let kind: UInt64
            let target: Int32
            switch instruction {
            case let .label(id): (kind, target) = (0, id)
            case let .jump(id): (kind, target) = (1, id)
            case let .jumpIfEqual(_, _, id), let .jumpIfNotNull(_, id): (kind, target) = (2, id)
            default: continue
            }
            input.append(UInt64(index))
            input.append(kind)
            input.append(UInt64(UInt32(bitPattern: target)))
        }
        guard input.count > 2 else { return [] }
        return LeanParser.kirLabelFailureIndices(input, limit: limit, bodyCount: body.count)
    }
}
