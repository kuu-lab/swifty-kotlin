import Foundation

public struct KIRDeclID: Hashable, Sendable {
    public let rawValue: Int32

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct KIRExprID: Hashable, Sendable {
    public let rawValue: Int32

    public static let invalid = KIRExprID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct KIRParameter: Sendable {
    public let symbol: SymbolID
    public let type: TypeID

    public init(symbol: SymbolID, type: TypeID) {
        self.symbol = symbol
        self.type = type
    }
}

public enum KIRBinaryOp: Equatable, Sendable {
    case add
    case subtract
    case multiply
    case divide
    case modulo
    case equal
    case notEqual
    case lessThan
    case lessOrEqual
    case greaterThan
    case greaterOrEqual
    case logicalAnd
    case logicalOr
}

public enum KIRUnaryOp: Equatable, Sendable {
    case not
    case unaryPlus
    case unaryMinus
}

public enum KIRExprKind: Equatable, Sendable, Codable {
    case intLiteral(Int64)
    case longLiteral(Int64)
    case uintLiteral(UInt64)
    case ulongLiteral(UInt64)
    case floatLiteral(Double)
    case doubleLiteral(Double)
    case charLiteral(UInt32)
    case boolLiteral(Bool)
    case stringLiteral(InternedString)
    case symbolRef(SymbolID)
    case externSymbolAddress(InternedString)
    case temporary(Int32)
    case null
    case unit
}

public enum KIRDispatchKind: Equatable, Sendable {
    case vtable(slot: Int)
    case itable(interfaceSlot: Int, methodSlot: Int)
    case itableDynamic(interfaceTypeID: Int64, methodSlot: Int)
}

public enum KIRReturnTarget: Hashable, Sendable {
    case function(SymbolID)
    case importedFunction(InternedString)
}

public enum KIRInstruction: Equatable, Sendable {
    case nop
    case beginBlock
    case endBlock
    case label(Int32)
    case jump(Int32)
    case jumpIfEqual(lhs: KIRExprID, rhs: KIRExprID, target: Int32)
    case constValue(result: KIRExprID, value: KIRExprKind)
    case binary(op: KIRBinaryOp, lhs: KIRExprID, rhs: KIRExprID, result: KIRExprID)
    case unary(op: KIRUnaryOp, operand: KIRExprID, result: KIRExprID)
    case nullAssert(operand: KIRExprID, result: KIRExprID)
    case call(symbol: SymbolID? = nil, callee: InternedString, arguments: [KIRExprID], result: KIRExprID?, canThrow: Bool, thrownResult: KIRExprID? = nil, isSuperCall: Bool = false, qualifiedSuperType: SymbolID? = nil)
    case virtualCall(symbol: SymbolID? = nil, callee: InternedString, receiver: KIRExprID, arguments: [KIRExprID], result: KIRExprID?, canThrow: Bool, thrownResult: KIRExprID? = nil, dispatch: KIRDispatchKind)
    case jumpIfNotNull(value: KIRExprID, target: Int32)
    case copy(from: KIRExprID, to: KIRExprID)
    case storeGlobal(value: KIRExprID, symbol: SymbolID)
    case loadGlobal(result: KIRExprID, symbol: SymbolID)
    case rethrow(value: KIRExprID)
    case returnIfEqual(lhs: KIRExprID, rhs: KIRExprID)
    case returnUnit
    case returnValue(KIRExprID)
    case nonLocalReturn(KIRExprID?, target: KIRReturnTarget? = nil)
    case beginNonLocalReturnScope(value: KIRExprID, target: Int32, function: KIRReturnTarget? = nil)
    case endNonLocalReturnScope
    case resumeNonLocalReturn(KIRExprID)
    case beginFinallyCleanup(skipping: Int)
    case endFinallyCleanup
    /// Sentinel markers delimiting an already-wrapped finally guard region.
    /// `appendThrowAwareInstructions` passes instructions between these
    /// sentinels through verbatim to prevent double-wrapping.
    case beginFinallyGuard
    case endFinallyGuard
}

public struct KIRFunction: Sendable {
    public let symbol: SymbolID
    public let name: InternedString
    public let params: [KIRParameter]
    public let returnType: TypeID
    public internal(set) var body: [KIRInstruction]
    public let isSuspend: Bool
    public let isInline: Bool
    public let isInlineOnly: Bool
    public let isTailrec: Bool
    public let sourceRange: SourceRange?
    public internal(set) var instructionLocations: [SourceRange?]

    public init(
        symbol: SymbolID, name: InternedString, params: [KIRParameter], returnType: TypeID,
        body: [KIRInstruction], isSuspend: Bool, isInline: Bool, isInlineOnly: Bool = false, isTailrec: Bool = false,
        sourceRange: SourceRange? = nil, instructionLocations: [SourceRange?] = []
    ) {
        self.symbol = symbol; self.name = name; self.params = params
        self.returnType = returnType; self.body = body
        self.isSuspend = isSuspend; self.isInline = isInline
        self.isInlineOnly = isInlineOnly
        self.isTailrec = isTailrec; self.sourceRange = sourceRange
        if instructionLocations.isEmpty {
            self.instructionLocations = Array(repeating: nil, count: body.count)
        } else {
            precondition(
                instructionLocations.count == body.count,
                "instructionLocations must be parallel to body (\(instructionLocations.count) != \(body.count))"
            )
            self.instructionLocations = instructionLocations
        }
    }

    public mutating func replaceBody(_ body: [KIRInstruction], locations: [SourceRange?]) {
        precondition(
            locations.count == body.count,
            "locations must be parallel to body (\(locations.count) != \(body.count))"
        )
        self.body = body
        instructionLocations = locations
    }
}

public struct KIRGlobal: Sendable {
    public let symbol: SymbolID
    public let type: TypeID
    public let isThreadLocal: Bool

    public init(symbol: SymbolID, type: TypeID, isThreadLocal: Bool = false) {
        self.symbol = symbol
        self.type = type
        self.isThreadLocal = isThreadLocal
    }
}

public struct KIRNominalType: Sendable, CustomStringConvertible {
    public let symbol: SymbolID
    public let memberDecls: [KIRDeclID]

    public var description: String {
        return "KIRNominalType(\(symbol.rawValue), members: \(memberDecls.count))"
    }

    public init(symbol: SymbolID, memberDecls: [KIRDeclID] = []) {
        self.symbol = symbol
        self.memberDecls = memberDecls
    }
}

public enum KIRDecl: Sendable {
    case function(KIRFunction)
    case global(KIRGlobal)
    case nominalType(KIRNominalType)
}

public struct KIRFile: Sendable, CustomStringConvertible {
    public let fileID: FileID
    public let decls: [KIRDeclID]

    public var description: String {
        return "KIRFile(\(fileID.rawValue), decls: \(decls.count))"
    }

    public init(fileID: FileID, decls: [KIRDeclID]) {
        self.fileID = fileID
        self.decls = decls
    }
}

public final class KIRArena {
    public private(set) var declarations: [KIRDecl] = []
    public private(set) var expressions: [KIRExprKind] = []
    public private(set) var exprTypes: [KIRExprID: TypeID] = [:]
    public private(set) var lambdaCaptureArgsBySymbol: [SymbolID: [KIRExprID]] = [:]
    var callableValueInfoByExprID: [KIRExprID: KIRCallableValueInfo] = [:]
    public private(set) var platformNullAssertMessages: [KIRExprID: InternedString] = [:]
    var receiverFirstLauncherLambdaSymbols: Set<SymbolID> = []
    // Actual source enum ordinal-name references. ABI lowering can introduce
    // these after enum synthesis, or the known helper symbol may lack a body.
    private(set) var enumOrdinalNameHelperDemands: Set<SymbolID> = []

    func recordEnumOrdinalNameHelperDemand(_ owner: SymbolID) {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            enumOrdinalNameHelperDemands.insert(owner)
            return
        }
        enumOrdinalNameHelperDemands.insert(owner)
    }

    private let parallelLock = NSLock()
    var isParallelTransformActive = false

    private var functionIndexBySymbol: [SymbolID: Int]?

    // Feature scans depend only on function flags, parameter emptiness, and
    // instruction bodies, not on expression storage or source locations.
    private(set) var featureScanInputsRevision: UInt64 = 0
    // A transform can replace any existing function, including when it also
    // appends declarations. Conservatively abandon append-only scan reuse on
    // every transform invocation, without comparing additional function bodies.
    fileprivate(set) var featureScanTransformGeneration: UInt64 = 0

    public init() {}

    public func appendDecl(_ decl: KIRDecl) -> KIRDeclID {
        let id = KIRDeclID(rawValue: Int32(declarations.count))
        declarations.append(decl)
        if case let .function(function) = decl {
            featureScanInputsRevision &+= 1
            if functionIndexBySymbol?[function.symbol] == nil {
                functionIndexBySymbol?[function.symbol] = Int(id.rawValue)
            }
        }
        return id
    }

    public func appendExpr(_ expr: KIRExprKind, type: TypeID? = nil) -> KIRExprID {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            let id = KIRExprID(rawValue: Int32(expressions.count))
            expressions.append(expr)
            if let type { exprTypes[id] = type }
            return id
        }
        let id = KIRExprID(rawValue: Int32(expressions.count))
        expressions.append(expr)
        if let type {
            exprTypes[id] = type
        }
        return id
    }

    public func appendTemporary(type: TypeID? = nil) -> KIRExprID {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            let id = KIRExprID(rawValue: Int32(expressions.count))
            expressions.append(.temporary(id.rawValue))
            if let type { exprTypes[id] = type }
            return id
        }
        let id = KIRExprID(rawValue: Int32(expressions.count))
        expressions.append(.temporary(id.rawValue))
        if let type {
            exprTypes[id] = type
        }
        return id
    }

    public func replaceExpr(_ id: KIRExprID, with expr: KIRExprKind) {
        if isParallelTransformActive {
            parallelLock.lock()
            let index = Int(id.rawValue)
            guard index >= 0, index < expressions.count else {
                parallelLock.unlock()
                return
            }
            expressions[index] = expr
            parallelLock.unlock()
            return
        }
        let index = Int(id.rawValue)
        guard index >= 0, index < expressions.count else {
            return
        }
        expressions[index] = expr
    }

    public func bindPlatformNullAssertMessage(_ result: KIRExprID, message: InternedString) {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            platformNullAssertMessages[result] = message
            return
        }
        platformNullAssertMessages[result] = message
    }

    public func decl(_ id: KIRDeclID) -> KIRDecl? {
        let index = Int(id.rawValue)
        guard index >= 0, index < declarations.count else {
            return nil
        }
        return declarations[index]
    }

    public func function(for symbol: SymbolID) -> KIRFunction? {
        // Worker closures may query during parallel transforms; use the
        // plain scan there so the lazy index is never mutated concurrently.
        guard !isParallelTransformActive else {
            return declarations.lazy.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl, function.symbol == symbol else {
                    return nil
                }
                return function
            }.first
        }
        if functionIndexBySymbol == nil {
            var index: [SymbolID: Int] = [:]
            index.reserveCapacity(declarations.count)
            for (declarationIndex, decl) in declarations.enumerated() {
                guard case let .function(function) = decl,
                      index[function.symbol] == nil
                else {
                    continue
                }
                index[function.symbol] = declarationIndex
            }
            functionIndexBySymbol = index
        }
        guard let declarationIndex = functionIndexBySymbol?[symbol] else {
            return nil
        }
        guard case let .function(function) = declarations[declarationIndex],
              function.symbol == symbol
        else {
            return declarations.lazy.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl, function.symbol == symbol else {
                    return nil
                }
                return function
            }.first
        }
        return function
    }

    public func expr(_ id: KIRExprID) -> KIRExprKind? {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            let index = Int(id.rawValue)
            guard index >= 0, index < expressions.count else { return nil }
            return expressions[index]
        }
        let index = Int(id.rawValue)
        guard index >= 0, index < expressions.count else {
            return nil
        }
        return expressions[index]
    }

    public func setExprType(_ type: TypeID, for id: KIRExprID) {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            guard Int(id.rawValue) >= 0, Int(id.rawValue) < expressions.count else { return }
            exprTypes[id] = type
            return
        }
        guard expr(id) != nil else {
            return
        }
        exprTypes[id] = type
    }

    public func exprType(_ id: KIRExprID) -> TypeID? {
        if isParallelTransformActive {
            parallelLock.lock()
            defer { parallelLock.unlock() }
            return exprTypes[id]
        }
        return exprTypes[id]
    }

    public func registerLambdaCaptureArgs(_ lambdaSymbol: SymbolID, captureArgs: [KIRExprID]) {
        lambdaCaptureArgsBySymbol[lambdaSymbol] = captureArgs
    }

    func callableValueInfo(for exprID: KIRExprID) -> KIRCallableValueInfo? {
        callableValueInfoByExprID[exprID]
    }

    public func transformFunctions(_ transform: (KIRFunction) -> KIRFunction) {
        featureScanTransformGeneration &+= 1
        // A caller can explicitly scan from inside a transform closure. That
        // snapshot is no longer an append-only prefix after later replacements.
        defer { featureScanTransformGeneration &+= 1 }
        if isParallelTransformActive {
            transformFunctionsParallel(transform)
            return
        }
        let startingRevision = featureScanInputsRevision
        for index in declarations.indices {
            guard case let .function(function) = declarations[index] else {
                continue
            }
            storeTransformedFunction(
                transform(function), replacing: function, at: index,
                startingRevision: startingRevision
            )
        }
    }

    private func storeTransformedFunction(
        _ transformed: KIRFunction, replacing original: KIRFunction,
        at index: Int, startingRevision: UInt64
    ) {
        if transformed.symbol != original.symbol {
            functionIndexBySymbol = nil
        }
        // Once any input changed during this transform, later functions do
        // not need body comparisons. An unchanged body/flags keeps the
        // whole-module feature snapshot reusable.
        if featureScanInputsRevision == startingRevision,
           transformed.isTailrec != original.isTailrec
            || transformed.isInline != original.isInline
            || transformed.isSuspend != original.isSuspend
            || transformed.params.isEmpty != original.params.isEmpty
            || transformed.body != original.body {
            featureScanInputsRevision &+= 1
        }
        declarations[index] = .function(transformed)
    }

    private func transformFunctionsParallel(_ transform: (KIRFunction) -> KIRFunction) {
        let functionIndices: [(Int, KIRFunction)] = declarations.enumerated().compactMap { index, decl in
            guard case let .function(function) = decl else { return nil }
            return (index, function)
        }
        let count = functionIndices.count
        let startingRevision = featureScanInputsRevision
        guard count > 4 else {
            for (index, function) in functionIndices {
                storeTransformedFunction(
                    transform(function), replacing: function, at: index,
                    startingRevision: startingRevision
                )
            }
            return
        }

        withoutActuallyEscaping(transform) { escapingTransform in
            let work = ParallelTransformWork(
                functions: functionIndices,
                transform: escapingTransform
            )
            DispatchQueue.concurrentPerform(iterations: count) { i in
                let result = work.transform(work.functions[i].1)
                work.lock.lock()
                work.results[i] = result
                work.lock.unlock()
            }
            for i in 0..<count {
                if let result = work.results[i] {
                    storeTransformedFunction(
                        result, replacing: functionIndices[i].1, at: functionIndices[i].0,
                        startingRevision: startingRevision
                    )
                }
            }
        }
    }
}

private final class ParallelDumpWork: @unchecked Sendable {
    let module: KIRModule
    let declarations: [KIRDecl]
    let names: KIRDumpNames
    let symbols: SymbolTable?
    let lock = NSLock()
    var results: [String]

    init(module: KIRModule, declarations: [KIRDecl], names: KIRDumpNames, symbols: SymbolTable?, batch: Range<Int>) {
        self.module = module
        self.declarations = declarations
        self.names = names
        self.symbols = symbols
        results = Array(repeating: "", count: batch.count)
    }
}

private final class ParallelTransformWork: @unchecked Sendable {
    let functions: [(Int, KIRFunction)]
    let transform: (KIRFunction) -> KIRFunction
    let lock = NSLock()
    var results: [Int: KIRFunction] = [:]

    init(functions: [(Int, KIRFunction)], transform: @escaping (KIRFunction) -> KIRFunction) {
        self.functions = functions
        self.transform = transform
    }
}

public struct KIRModuleFeatures: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let hasBeginEndBlock         = KIRModuleFeatures(rawValue: 1 << 0)
    public static let hasBinaryOp              = KIRModuleFeatures(rawValue: 1 << 1)
    public static let hasUnaryOp               = KIRModuleFeatures(rawValue: 1 << 2)
    public static let hasNullAssert            = KIRModuleFeatures(rawValue: 1 << 3)
    public static let hasTailrecFunction       = KIRModuleFeatures(rawValue: 1 << 4)
    public static let hasInlineFunction        = KIRModuleFeatures(rawValue: 1 << 5)
    public static let hasSuspendFunction       = KIRModuleFeatures(rawValue: 1 << 6)
    public static let hasNonTerminatedFunction = KIRModuleFeatures(rawValue: 1 << 7)
}

public final class KIRModule {
    public let files: [KIRFile]
    public let arena: KIRArena
    public private(set) var executedLowerings: [String]
    public private(set) var stage: KIRStage
    package var inlineBodiesBeforeCoroutineLowering: [SymbolID: [KIRInstruction]] = [:]
    package var inlineBodiesBeforeFinallyLowering: [SymbolID: [KIRInstruction]] = [:]

    private let rawValueClassPayloadsLock = NSLock()
    private var rawValueClassPayloads: Set<KIRExprID> = []

    func markRawValueClassPayload(_ expression: KIRExprID) {
        rawValueClassPayloadsLock.lock()
        defer { rawValueClassPayloadsLock.unlock() }
        rawValueClassPayloads.insert(expression)
    }

    func isRawValueClassPayload(_ expression: KIRExprID) -> Bool {
        rawValueClassPayloadsLock.lock()
        defer { rawValueClassPayloadsLock.unlock() }
        return rawValueClassPayloads.contains(expression)
    }

    public private(set) var nonThrowingClosureCallees: Set<InternedString> = []

    public private(set) var features: KIRModuleFeatures = []
    public private(set) var usedCallees: Set<InternedString> = []
    private var featuresScanned = false
    private var scannedFeaturePrefix: (declarationCount: Int, transformGeneration: UInt64)?

    public func ensureFeaturesScanned() {
        guard !featuresScanned else { return }
        if let prefix = scannedFeaturePrefix,
           prefix.transformGeneration == arena.featureScanTransformGeneration,
           prefix.declarationCount <= arena.declarations.count {
            // Only appendDecl has changed the declaration list since this
            // snapshot. Existing function bodies/flags are value-semantic;
            // appends can only add features and used callees.
            scanFeatures(from: prefix.declarationCount, features: features, callees: usedCallees)
        } else {
            scanFeatures()
        }
    }

    /// Lowering passes synthesize new instructions (e.g.
    /// `DataEnumSealedSynthesisPass` emits `kk_op_mul` / `kk_op_add` for
    /// data-class `hashCode`), so a snapshot taken before the pass pipeline
    /// must not drive later `shouldRun` gates.
    public func invalidateFeatureScan() {
        featuresScanned = false
        scannedFeaturePrefix = nil
    }

    // LoweringPhase has already checked the tracked arena revision. Only this
    // path may preserve the prefix; explicit external invalidation stays full.
    func invalidateFeatureScanForTrackedArenaChange() {
        featuresScanned = false
    }

    public init(
        files: [KIRFile],
        arena: KIRArena,
        executedLowerings: [String] = []
    ) {
        self.files = files
        self.arena = arena
        self.executedLowerings = executedLowerings
        self.stage = .raw
    }

    public func scanFeatures() {
        scanFeatures(from: 0, features: [], callees: [])
    }

    private func scanFeatures(
        from start: Int, features initialFeatures: KIRModuleFeatures,
        callees initialCallees: Set<InternedString>
    ) {
        var feats = initialFeatures
        var callees = initialCallees
        for decl in arena.declarations[start...] {
            guard case let .function(function) = decl else { continue }
            if function.isTailrec { feats.insert(.hasTailrecFunction) }
            if function.isInline { feats.insert(.hasInlineFunction) }
            if function.isSuspend { feats.insert(.hasSuspendFunction) }
            if let last = function.body.last {
                switch last {
                case .returnUnit, .returnValue: break
                default: feats.insert(.hasNonTerminatedFunction)
                }
            } else if function.params.isEmpty {
                feats.insert(.hasNonTerminatedFunction)
            }
            for instruction in function.body {
                switch instruction {
                case .beginBlock, .endBlock:
                    feats.insert(.hasBeginEndBlock)
                case .binary:
                    feats.insert(.hasBinaryOp)
                case .unary:
                    feats.insert(.hasUnaryOp)
                case .nullAssert:
                    feats.insert(.hasNullAssert)
                case let .call(_, callee, _, _, _, _, _, _),
                     let .virtualCall(_, callee, _, _, _, _, _, _):
                    callees.insert(callee)
                default:
                    break
                }
            }
        }
        features = feats
        usedCallees = callees
        scannedFeaturePrefix = (arena.declarations.count, arena.featureScanTransformGeneration)
        featuresScanned = true
    }

    public var functionCount: Int {
        arena.declarations.reduce(0) { partial, decl in
            if case .function = decl {
                return partial + 1
            }
            return partial
        }
    }

    public var symbolCount: Int {
        var seen: Set<SymbolID> = []
        for decl in arena.declarations {
            switch decl {
            case let .function(fn):
                seen.insert(fn.symbol)
            case let .global(global):
                seen.insert(global.symbol)
            case let .nominalType(nominal):
                seen.insert(nominal.symbol)
            }
        }
        return seen.count
    }

    public func recordLowering(_ name: String) {
        executedLowerings.append(name)
    }

    func validateLoweringStage(
        passName: String,
        required: KIRStage,
        produced: KIRStage
    ) throws {
        #if DEBUG
        guard stage == required else {
            throw KIRStageViolation.unexpectedInput(
                passName: passName,
                required: required,
                actual: stage
            )
        }
        guard produced >= required else {
            throw KIRStageViolation.regressingOutput(
                passName: passName,
                required: required,
                produced: produced
            )
        }
        #endif
    }

    func advanceLoweringStage(to stage: KIRStage) {
        self.stage = stage
    }

    public func dump(interner: StringInterner, symbols: SymbolTable?) -> String {
        var output = KIRDumpOutput(reservingBytes: estimatedDumpLineCount() * KIRDumpOutput.estimatedBytesPerLine)
        renderDump(interner: interner, symbols: symbols, into: &output) { _ in }
        return output.text
    }

    public func dump(
        interner: StringInterner,
        symbols: SymbolTable?,
        chunkBytes: Int,
        write: (String) throws -> Void
    ) rethrows {
        var output = KIRDumpOutput(reservingBytes: chunkBytes)
        try renderDump(interner: interner, symbols: symbols, into: &output) { output in
            if output.byteCount >= chunkBytes {
                try write(output.drain(reservingBytes: chunkBytes))
            }
        }
        if output.byteCount > 0 {
            try write(output.drain(reservingBytes: 0))
        }
    }

    private func renderDump(
        interner: StringInterner,
        symbols: SymbolTable?,
        into output: inout KIRDumpOutput,
        flush: (inout KIRDumpOutput) throws -> Void
    ) rethrows {
        let names = KIRDumpNames(interner)
        let declarations = arena.declarations
        var batchStart = 0
        while batchStart < declarations.count {
            let batch = batchStart ..< min(batchStart + Self.dumpBatchSize, declarations.count)
            for rendered in renderDeclarations(declarations, in: batch, names: names, symbols: symbols) {
                output.appendLine(rendered)
                try flush(&output)
            }
            batchStart = batch.upperBound
        }
        if !executedLowerings.isEmpty {
            output.appendLine("lowerings: \(executedLowerings.joined(separator: ", "))")
        }
    }

    private static let dumpBatchSize = 256
    private static let parallelDumpThreshold = 8

    private func renderDeclarations(
        _ declarations: [KIRDecl],
        in batch: Range<Int>,
        names: KIRDumpNames,
        symbols: SymbolTable?
    ) -> [String] {
        guard batch.count >= Self.parallelDumpThreshold else {
            return batch.map { renderDeclaration(declarations[$0], index: $0, names: names, symbols: symbols) }
        }
        let work = ParallelDumpWork(module: self, declarations: declarations, names: names, symbols: symbols, batch: batch)
        DispatchQueue.concurrentPerform(iterations: batch.count) { offset in
            let index = batch.lowerBound + offset
            let rendered = work.module.renderDeclaration(
                work.declarations[index], index: index, names: work.names, symbols: work.symbols
            )
            work.lock.lock()
            work.results[offset] = rendered
            work.lock.unlock()
        }
        return work.results
    }

    fileprivate func renderDeclaration(
        _ decl: KIRDecl,
        index: Int,
        names: KIRDumpNames,
        symbols: SymbolTable?
    ) -> String {
        switch decl {
        case let .function(function):
            var output = KIRDumpOutput(reservingBytes: (function.body.count + 1) * KIRDumpOutput.estimatedBytesPerLine)
            let name = names.resolve(function.name)
            output.appendLine("decl[\(index)] function #\(function.symbol.rawValue) \(name) params=\(function.params.count) suspend=\(function.isSuspend) inline=\(function.isInline)")
            for instruction in function.body {
                output.appendLine { line in
                    line += "  "
                    appendInstruction(instruction, names: names, symbols: symbols, to: &line)
                }
            }
            return output.text
        case .global:
            return "decl[\(index)] global"
        case let .nominalType(nominal):
            if let symbolName = symbols?.name(of: nominal.symbol) {
                return "decl[\(index)] type \(names.resolve(symbolName))"
            }
            return "decl[\(index)] type"
        }
    }

    private func estimatedDumpLineCount() -> Int {
        arena.declarations.reduce(1) { count, decl in
            if case let .function(function) = decl {
                return count + 1 + function.body.count
            }
            return count + 1
        }
    }

    private func appendInstruction(
        _ instruction: KIRInstruction,
        names: KIRDumpNames,
        symbols: SymbolTable?,
        to out: inout String
    ) {
        switch instruction {
        case .nop:
            out += "nop"
        case .beginBlock:
            out += "beginBlock"
        case .endBlock:
            out += "endBlock"
        case let .label(id):
            out += "label L\(id)"
        case let .jump(target):
            out += "jump L\(target)"
        case let .jumpIfEqual(lhs, rhs, target):
            out += "jumpIfEqual r\(lhs.rawValue), r\(rhs.rawValue) -> L\(target)"
        case let .constValue(result, value):
            out += "const r\(result.rawValue)=\(valueDescription(value, names: names))"
        case let .binary(op, lhs, rhs, result):
            out += "binary \(op.dumpName) r\(lhs.rawValue), r\(rhs.rawValue) -> r\(result.rawValue)"
        case let .unary(op, operand, result):
            out += "unary \(op.dumpName) r\(operand.rawValue) -> r\(result.rawValue)"
        case let .nullAssert(operand, result):
            out += "nullAssert r\(operand.rawValue) -> r\(result.rawValue)"
        case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
            out += "call "
            out += names.resolve(callee)
            appendSymbolLabel(symbol, names: names, symbols: symbols, to: &out)
            appendRegisterList(arguments, to: &out)
            appendRegisterSlot(" ret=", result, to: &out)
            out += canThrow ? " thrown=true" : " thrown=false"
            appendThrownResult(thrownResult, to: &out)
            if isSuperCall {
                out += " super=1"
            }
            if let qualifiedSuperType {
                out += " qualifiedSuper=\(qualifiedSuperType.rawValue)"
            }
        case let .virtualCall(symbol, callee, receiver, arguments, result, canThrow, thrownResult, dispatch):
            out += "virtualCall "
            out += names.resolve(callee)
            appendSymbolLabel(symbol, names: names, symbols: symbols, to: &out)
            out += " receiver=r\(receiver.rawValue)"
            appendRegisterList(arguments, to: &out)
            appendRegisterSlot(" ret=", result, to: &out)
            out += canThrow ? " thrown=true" : " thrown=false"
            appendThrownResult(thrownResult, to: &out)
            switch dispatch {
            case let .vtable(slot):
                out += " dispatch=vtable[\(slot)]"
            case let .itable(interfaceSlot, methodSlot):
                out += " dispatch=itable[\(interfaceSlot):\(methodSlot)]"
            case let .itableDynamic(interfaceTypeID, methodSlot):
                out += " dispatch=itableDynamic[\(interfaceTypeID):\(methodSlot)]"
            }
        case let .jumpIfNotNull(value, target):
            out += "jumpIfNotNull r\(value.rawValue) -> L\(target)"
        case let .copy(from, to):
            out += "copy r\(from.rawValue) -> r\(to.rawValue)"
        case let .storeGlobal(value, symbol):
            out += "storeGlobal r\(value.rawValue) -> s\(symbol.rawValue)"
        case let .loadGlobal(result, symbol):
            out += "loadGlobal s\(symbol.rawValue) -> r\(result.rawValue)"
        case let .rethrow(value):
            out += "rethrow r\(value.rawValue)"
        case let .returnIfEqual(lhs, rhs):
            out += "returnIfEqual r\(lhs.rawValue), r\(rhs.rawValue)"
        case .returnUnit:
            out += "returnUnit"
        case let .returnValue(value):
            out += "return r\(value.rawValue)"
        case let .nonLocalReturn(value, target):
            if let value {
                out += "nonLocalReturn r\(value.rawValue)" + (target.map { " target=\($0.dumpDescription(names: names))" } ?? "")
            } else {
                out += "nonLocalReturnUnit" + (target.map { " target=\($0.dumpDescription(names: names))" } ?? "")
            }
        case .beginFinallyGuard:
            out += "beginFinallyGuard"
        case let .beginNonLocalReturnScope(value, target, function):
            out += "beginNonLocalReturnScope r\(value.rawValue), L\(target)" + (function.map { " function=\($0.dumpDescription(names: names))" } ?? "")
        case .endNonLocalReturnScope:
            out += "endNonLocalReturnScope"
        case let .resumeNonLocalReturn(value):
            out += "resumeNonLocalReturn r\(value.rawValue)"
        case let .beginFinallyCleanup(skipping):
            out += "beginFinallyCleanup skipping=\(skipping)"
        case .endFinallyCleanup:
            out += "endFinallyCleanup"
        case .endFinallyGuard:
            out += "endFinallyGuard"
        }
    }

    private func appendSymbolLabel(
        _ symbol: SymbolID?,
        names: KIRDumpNames,
        symbols: SymbolTable?,
        to out: inout String
    ) {
        out += " symbol="
        if let symbol, let name = symbols?.name(of: symbol) {
            out += names.resolve(name)
        } else {
            out += "_"
        }
    }

    private func appendRegisterList(_ registers: [KIRExprID], to out: inout String) {
        out += " args=["
        for (position, register) in registers.enumerated() {
            if position > 0 {
                out += ", "
            }
            out += "r\(register.rawValue)"
        }
        out += "]"
    }

    private func appendThrownResult(_ register: KIRExprID?, to out: inout String) {
        if let register {
            out += " thrownResult=r\(register.rawValue)"
        }
    }

    private func appendRegisterSlot(_ label: String, _ register: KIRExprID?, to out: inout String) {
        out += label
        if let register {
            out += "r\(register.rawValue)"
        } else {
            out += "_"
        }
    }

    private func valueDescription(_ value: KIRExprKind, names: KIRDumpNames) -> String {
        switch value {
        case let .intLiteral(literal):
            return "intLiteral(\(literal))"
        case let .longLiteral(literal):
            return "longLiteral(\(literal))"
        case let .uintLiteral(literal):
            return "uintLiteral(\(literal))"
        case let .ulongLiteral(literal):
            return "ulongLiteral(\(literal))"
        case let .floatLiteral(literal):
            return "floatLiteral(\(String(reflecting: literal)))"
        case let .doubleLiteral(literal):
            return "doubleLiteral(\(String(reflecting: literal)))"
        case let .charLiteral(literal):
            return "charLiteral(\(literal))"
        case let .boolLiteral(literal):
            return "boolLiteral(\(literal))"
        case let .stringLiteral(interned):
            return "stringLiteral(\"\(names.resolve(interned))\")"
        case let .symbolRef(symbol):
            return "symbolRef(\(symbol.dumpDescription))"
        case let .externSymbolAddress(interned):
            return "externSymbolAddress(\"\(names.resolve(interned))\")"
        case let .temporary(index):
            return "temporary(\(index))"
        case .null:
            return "null"
        case .unit:
            return "unit"
        }
    }
}

struct KIRDumpNames {
    private let values: [String]

    init(_ interner: StringInterner) {
        values = interner.snapshotValues()
    }

    func resolve(_ id: InternedString) -> String {
        let index = Int(id.rawValue)
        guard index >= 0, index < values.count else {
            return ""
        }
        return values[index]
    }
}

struct KIRDumpOutput {
    static let estimatedBytesPerLine = 64

    private(set) var text = ""
    private var isEmpty = true

    init(reservingBytes: Int) {
        text.reserveCapacity(reservingBytes)
    }

    var byteCount: Int {
        text.utf8.count
    }

    mutating func drain(reservingBytes: Int) -> String {
        let chunk = text
        text = ""
        text.reserveCapacity(reservingBytes)
        return chunk
    }

    mutating func appendLine(_ line: String) {
        appendLine { $0 += line }
    }

    mutating func appendLine(_ build: (inout String) -> Void) {
        if isEmpty {
            isEmpty = false
        } else {
            text += "\n"
        }
        build(&text)
    }
}

private extension SymbolID {
    var dumpDescription: String {
        "s\(rawValue)"
    }
}

private extension KIRReturnTarget {
    func dumpDescription(names: KIRDumpNames) -> String {
        switch self {
        case let .function(symbol):
            "function(\(symbol.dumpDescription))"
        case let .importedFunction(name):
            "importedFunction(\"\(names.resolve(name))\")"
        }
    }
}

private extension KIRBinaryOp {
    var dumpName: String {
        switch self {
        case .add: "add"
        case .subtract: "subtract"
        case .multiply: "multiply"
        case .divide: "divide"
        case .modulo: "modulo"
        case .equal: "equal"
        case .notEqual: "notEqual"
        case .lessThan: "lessThan"
        case .lessOrEqual: "lessOrEqual"
        case .greaterThan: "greaterThan"
        case .greaterOrEqual: "greaterOrEqual"
        case .logicalAnd: "logicalAnd"
        case .logicalOr: "logicalOr"
        }
    }
}

private extension KIRUnaryOp {
    var dumpName: String {
        switch self {
        case .not: "not"
        case .unaryPlus: "unaryPlus"
        case .unaryMinus: "unaryMinus"
        }
    }
}

final class KIRContext {
    let diagnostics: DiagnosticEngine
    let options: CompilerOptions
    let interner: StringInterner
    let sema: SemaModule?
    let nominalDispatchCache = KIRNominalDispatchCache()

    func boxingCallees(in arena: KIRArena) -> BoxingCalleeTable {
        // Explicit parallel transforms retain their original construction path
        // rather than mutating shared context-owned cache state.
        if arena.isParallelTransformActive {
            return BoxingCalleeTable(interner: interner)
        }
        return interner.cachedBoxingCallees {
            BoxingCalleeTable(interner: interner)
        }
    }

    init(
        diagnostics: DiagnosticEngine,
        options: CompilerOptions,
        interner: StringInterner,
        sema: SemaModule? = nil
    ) {
        self.diagnostics = diagnostics
        self.options = options
        self.interner = interner
        self.sema = sema
    }
}

protocol KIRPass {
    static var name: String { get }
    func run(module: KIRModule, ctx: KIRContext) throws
}
