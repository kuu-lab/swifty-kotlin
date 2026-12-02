import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct LeanLexerByteSlice {
    let count: UInt8
    let first: UInt8
    let second: UInt8
    let third: UInt8
    let fourth: UInt8
    let fifth: UInt8

    static let empty = LeanLexerByteSlice(count: 0, first: 0, second: 0, third: 0, fourth: 0, fifth: 0)
}

enum LeanByteScanResult<Value> {
    case success(Value)
    case invalidInput
    case unavailable
}

enum LeanParser {
    private typealias Initialize = @convention(c) () -> Int32
    private typealias ReadToken = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias ReadStringToken = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias RecordCache = @convention(c) (UnsafeMutableRawPointer, Int, Int, UInt8) -> Void
    private typealias ReportBudget = @convention(c) (UnsafeMutableRawPointer, Int) -> Void
    private typealias ParseFileItem = @convention(c) (UnsafeMutableRawPointer, UInt8) -> UInt64
    private typealias EmitFileItem = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt) -> UInt
    private typealias ParseFile = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutableRawPointer, ReadToken, RecordCache, ReportBudget,
        ParseFileItem, EmitFileItem, Int, Int, UInt32
    ) -> UInt64
    private typealias CanStart = @convention(c) (UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8) -> Int32
    private typealias FunctionParameterBoundary = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, Int
    ) -> UInt64
    private typealias DefaultValueSeparatorScan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int
    ) -> UInt64
    private typealias ScanStringLiteral = @convention(c) (
        UnsafeMutableRawPointer, ReadStringToken, Int, Int, UInt64
    ) -> UInt64
    private typealias WriteLocalDestructuring = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int) -> Void
    private typealias ScanLocalDestructuring = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, WriteLocalDestructuring, Int, Int, UInt8
    ) -> UInt64
    private typealias Lookahead = @convention(c) (UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8, UInt) -> UInt
    private typealias DeclarationVisibilityPlan = @convention(c) (UInt8) -> UInt64
    private typealias AccessorVisibilityViolations = @convention(c) (UInt8, UInt8, UInt8) -> UInt8
    private typealias ClassifyToken = @convention(c) (UInt8) -> Int32
    private typealias ClassifyBoundary = @convention(c) (UInt8, UInt8, UInt8) -> Int32
    private typealias RecognizeSymbol = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias RecognizeIdentifier = @convention(c) (UnsafePointer<UInt8>, Int) -> UInt64
    private typealias DecodeIntegerLiteral = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>
    ) -> UInt64
    private typealias ScanTrivia = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt64
    private typealias EncodeLEB128 = @convention(c) (UInt64, UnsafeMutablePointer<UInt8>, Int) -> Int
    private typealias PlaceWasmStaticData = @convention(c) (UInt64, UInt64) -> UInt64
    private typealias FinishWasmStaticData = @convention(c) (UInt64) -> UInt64
    private typealias EncodeModifiedUTF8 = @convention(c) (
        UnsafePointer<UInt16>?, Int, UnsafeMutablePointer<UInt8>?, Int
    ) -> UInt64
    private typealias DecodeModifiedUTF8 = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt16>?, Int
    ) -> UInt64
    private typealias ComputeBlockNormalization = @convention(c) (UnsafePointer<UInt8>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeTailrecPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeConstructorDelegation = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UInt8, UnsafeMutablePointer<UInt8>?
    ) -> Int32
    private typealias GCRootClearance = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeStackMapFrames = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> Int
    private typealias PlaceJVMConstant = @convention(c) (UInt16, UInt16, UInt8) -> UInt32
    private typealias ComputeVirtualCallPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeSignatureVariancePrefix = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeSuspendArgumentReshape = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeVerificationTypeTag = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias JVMNumericConversion = @convention(c) (UInt8, UInt8) -> UInt32
    private typealias JVMNarrowingOpcode = @convention(c) (UInt8) -> UInt8
    private typealias ComputeValueClassCarrier = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias EvaluateConstantInteger = @convention(c) (UInt8, UInt8, UInt64, UInt64, UnsafeMutablePointer<UInt64>) -> UInt8
    private typealias ComputeAdaptedReferenceRouting = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeDefaultMaskLayout = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeComposeMaskPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    typealias ConstraintBoundSubtype = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> UInt8
    typealias ConstraintBoundOutput = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, UInt32, UInt64) -> Void
    private typealias PropagateConstraintBounds = @convention(c) (
        UnsafePointer<UInt64>, Int, Int, Int, UnsafeMutableRawPointer, ConstraintBoundSubtype, ConstraintBoundOutput
    ) -> Int32
    typealias OverloadQuery = @convention(c) (UnsafeRawPointer, UInt8, Int, Int) -> UInt64
    private typealias SelectOverload = @convention(c) (Int, UnsafeRawPointer, OverloadQuery) -> UInt64
    private typealias RouteAnnotationUseSite = @convention(c) (UInt8, UInt8) -> UInt8
    private typealias ComputeOverrideDefaultProvider = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeInterfaceMethodSelection = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias MethodDescriptor = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>?) -> Int
    private typealias ComputeDeflateHuffman = @convention(c) (UnsafePointer<Int>?, Int, UnsafeMutablePointer<UInt64>, Int) -> Int
    private typealias ComputeWasmControlFlowIntervals = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ComputeSignatureClassRefs = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias DecodeKotlinMetadata = @convention(c) (UnsafePointer<UInt16>?, Int, UInt8, Int, UnsafeMutablePointer<UInt8>?, Int) -> UInt
    private typealias CompareMavenVersions = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafePointer<UInt64>?, Int
    ) -> UInt64
    private typealias ScanUnicodeEscape = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias ScanUTF8Scalar = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias Scan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, RecordCache, ReportBudget, Int, Int, UInt32
    ) -> UInt64
    private typealias ScanAnnotationPrefix = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, ReportBudget, Int, Int, UInt32
    ) -> UInt64
    private typealias FlaggedScan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, RecordCache, ReportBudget, Int, Int, UInt8, UInt32
    ) -> UInt64
    private typealias ScanGroup = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, RecordCache, ReportBudget,
        Int, Int, UInt8, UInt8, UInt8, UInt32
    ) -> UInt64
    private typealias CoroutineLiveness = @convention(c) (
        UnsafePointer<UInt>?, UnsafePointer<UInt>?,
        UnsafePointer<UInt>?, UnsafePointer<UInt>?,
        UnsafePointer<UInt>?, UnsafePointer<UInt>?,
        UnsafeMutablePointer<UInt64>?, UnsafeMutablePointer<UInt64>?, UInt, UInt
    ) -> UInt64

    private struct FlatLivenessRows {
        var offsets: [UInt] = [0]
        var values: [UInt] = []

        init(_ rows: [[UInt]]) {
            for row in rows {
                values.append(contentsOf: row)
                offsets.append(UInt(values.count))
            }
        }
    }
    private typealias GCRootFramePlan = @convention(c) (
        UnsafePointer<UInt32>?, Int,
        UnsafePointer<UInt32>?, Int,
        UnsafeMutablePointer<UInt64>?, UnsafeMutablePointer<UInt64>?
    ) -> UInt64
    private typealias WordPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias InlineBudget = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias InlineLabels = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    typealias IntegerNarrowingPlan = @convention(c) (UInt8, UInt8) -> UInt16
    private typealias ValueClassReadPlan = @convention(c) (UInt64) -> UInt64
    private typealias PropertyAccessorSlots = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias FinallyCleanupPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ExternalPhysicalSignature = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias PhysicalRepr = @convention(c) (UInt64) -> UInt64
    private typealias PhysicalFieldIndex = @convention(c) (UInt64) -> UInt64
    private typealias GCFrameExit = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64
    private typealias ClosureCaptureDecision = @convention(c) (UInt64) -> UInt64
    private typealias CoroutineResumeDecision = @convention(c) (UInt64) -> UInt64
    private typealias NullAssertDecision = @convention(c) (UInt64) -> UInt64
    private typealias ProjectionCompositionTable = @convention(c) (UInt8) -> UInt64

    private typealias CalleeEntryKey = @convention(c) (UInt64, UInt64, UInt64, UInt64) -> UInt64
    private typealias CalleePrimitiveAlias = @convention(c) (UInt64, UInt64) -> UInt64

    private typealias WasmBranchDepth = @convention(c) (
        UnsafePointer<Int32>?, Int, UInt32, UnsafeMutablePointer<UInt64>?
    ) -> Int32

    private enum WasmBranchDepthFailure: Error {
        case runtimeUnavailable
    }
    private typealias EmitLambdaParameterRange = @convention(c) (UnsafeMutableRawPointer, Int, Int) -> Void
    private typealias ScanLambdaParameterRanges = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, EmitLambdaParameterRange, Int, UInt8
    ) -> UInt64

    private final class LambdaParameterScanState {
        let tokens: UnsafeBufferPointer<Token>
        var ranges: [Range<Int>] = []

        init(tokens: UnsafeBufferPointer<Token>) {
            self.tokens = tokens
        }
    }
    private typealias CompareOverrideVisibility = @convention(c) (UInt8, UInt8) -> UInt8

    private struct Bindings: Sendable {
        let parseFile: ParseFile
        let canStart: CanStart
        let functionParameterBoundary: FunctionParameterBoundary
        let defaultValueSeparator: DefaultValueSeparatorScan
        let scanStringLiteral: ScanStringLiteral
        let localDestructuring: ScanLocalDestructuring
        let lookahead: Lookahead
        let declarationVisibilityPlan: DeclarationVisibilityPlan
        let accessorVisibilityViolations: AccessorVisibilityViolations
        let classifyBeforeNewline: ClassifyToken
        let classifySplitOnNewline: ClassifyToken
        let classifyStatementStop: ClassifyBoundary
        let dispatchControlFlowBody: ClassifyToken
        let scanUnicodeEscape: ScanUnicodeEscape
        let scanUTF8Scalar: ScanUTF8Scalar
        let scan: Scan
        let declarationPrefix: FlaggedScan
        let blockDispatch: FlaggedScan
        let annotationPrefix: ScanAnnotationPrefix
        let propertyAccessor: FlaggedScan
        let scanGroup: ScanGroup
        let calleeEntryKey: CalleeEntryKey
        let calleePrimitiveAlias: CalleePrimitiveAlias
        let wasmBranchDepth: WasmBranchDepth
        let coroutineLiveness: CoroutineLiveness
        let recognizeSymbol: RecognizeSymbol
        let recognizeIdentifier: RecognizeIdentifier
        let scanTrivia: ScanTrivia
        let gcRootFramePlan: GCRootFramePlan
        let decodeIntegerLiteral: DecodeIntegerLiteral
        let encodeUnsignedLEB128: EncodeLEB128
        let encodeSignedLEB128: EncodeLEB128
        let placeWasmStaticData: PlaceWasmStaticData
        let finishWasmStaticData: FinishWasmStaticData
        let encodeModifiedUTF8: EncodeModifiedUTF8
        let decodeModifiedUTF8: DecodeModifiedUTF8
        let controlFlowBlocks: WordPlan
        let coroutineReachability: WordPlan
        let kirReadPlan: WordPlan
        let computeBlockNormalization: ComputeBlockNormalization
        let computeTailrecPlan: ComputeTailrecPlan
        let computeConstructorDelegation: ComputeConstructorDelegation
        let gcRootClearance: GCRootClearance
        let computeStackMapFrames: ComputeStackMapFrames
        let placeJVMConstant: PlaceJVMConstant
        let virtualCallPlan: ComputeVirtualCallPlan
        let signatureVariancePrefix: ComputeSignatureVariancePrefix
        let suspendArgumentReshape: ComputeSuspendArgumentReshape
        let verificationTypeTag: ComputeVerificationTypeTag
        let jvmNumericConversion: JVMNumericConversion
        let jvmNarrowingOpcode: JVMNarrowingOpcode
        let valueClassCarrier: ComputeValueClassCarrier
        let evaluateConstantInteger: EvaluateConstantInteger
        let adaptedReferenceRouting: ComputeAdaptedReferenceRouting
        let defaultMaskLayout: ComputeDefaultMaskLayout
        let composeMaskPlan: ComputeComposeMaskPlan
        let propagateConstraintBounds: PropagateConstraintBounds
        let selectOverload: SelectOverload
        let explicitAnnotationUsageSite: RouteAnnotationUseSite
        let overrideDefaultProvider: ComputeOverrideDefaultProvider
        let overrideDefaultProviderBatch: LeanBatchCall.EntryPoint?
        let interfaceMethodSelection: ComputeInterfaceMethodSelection
        let methodDescriptor: MethodDescriptor
        let deflateHuffman: ComputeDeflateHuffman
        let wasmControlFlowIntervals: ComputeWasmControlFlowIntervals
        let signatureClassRefs: ComputeSignatureClassRefs
        let decodeKotlinMetadata: DecodeKotlinMetadata
        let compareMavenVersions: CompareMavenVersions
        let inlineBudget: InlineBudget
        let inlineLabels: InlineLabels
        let integerNarrowingPlan: IntegerNarrowingPlan
        let valueClassReadPlan: ValueClassReadPlan
        let propertyAccessorSlots: PropertyAccessorSlots
        let finallyCleanupPlan: FinallyCleanupPlan
        let externalPhysicalSignature: ExternalPhysicalSignature
        let physicalRepr: PhysicalRepr
        let physicalFieldIndex: PhysicalFieldIndex
        let gcFrameExit: GCFrameExit
        let closureCaptureDecision: ClosureCaptureDecision
        let coroutineResumeDecision: CoroutineResumeDecision
        let nullAssertDecision: NullAssertDecision
        let projectionCompositionTable: ProjectionCompositionTable
        let lambdaParameterRanges: ScanLambdaParameterRanges
        let compareOverrideVisibility: CompareOverrideVisibility
    }

    private static let readToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        return LeanParser.encodeToken(parser, index: index)
    }

    private static let readTokenKind: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        return tokenCode(parser.stream.peek(index - parser.stream.index).kind).rawValue
    }

    private static let readTypeArgumentToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        return encodeToken(parser, index: index, forTypeArgumentRecovery: true)
    }

    private static let parseFileItem: ParseFileItem = { state, code in
        let file = Unmanaged<KotlinParser.FileAssembly>.fromOpaque(state).takeUnretainedValue()
        guard let dispatch = TopLevelDispatch(rawValue: UInt64(code)),
              let node = file.parseItem(dispatch), let cursor = UInt64(exactly: file.cursor),
              cursor <= UInt64.max >> 8
        else { return UInt64.max }
        return (cursor << 8) | UInt64(syntaxKindCode(node.kind))
    }

    private static let emitFileItem: EmitFileItem = { state, flags, separators in
        let file = Unmanaged<KotlinParser.FileAssembly>.fromOpaque(state).takeUnretainedValue()
        guard let count = Int(exactly: separators),
              let cursor = file.emitItem(FilePlacementAction(flags: flags), separators: count)
        else { return UInt.max }
        return UInt(cursor)
    }

    private static let readFileTopLevelToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        if index == parser.stream.index {
            switch parser.stream.peek().kind {
            case .keyword(.package): return TokenCode.packageKeyword.rawValue
            case .keyword(.import): return TokenCode.importKeyword.rawValue
            default: break
            }
        }
        return LeanParser.encodeToken(parser, index: index)
    }

    private static let readReceiverToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        return LeanParser.encodeToken(parser, index: index, includesReceiverTarget: true)
    }

    private static let readPropertyTailToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<UInt32>.self).pointee
        return tokens.indices.contains(index) ? tokens[index] : TokenCode.eof.rawValue
    }

    private static let readEmptyLambdaParamTypeToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(tokens[index].kind).rawValue
    }

    private static let readFunctionParameterToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let token = tokens[index]
        return tokenCode(token.kind).rawValue | (token.kind.isLabelName ? 512 : 0)
    }

    private static let readCallArgumentToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let kind = tokens[index].kind
        return tokenCode(kind).rawValue | (kind.isLabelName ? 512 : 0)
    }

    private static let readStringToken: ReadStringToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return StringTokenCode.eof }
        return StringTokenCode.encode(tokens[index].kind) ?? StringTokenCode.other
    }

    struct LocalDestructuringPlan: Equatable {
        struct Entry: Equatable {
            let name: Int?
            let property: Int?
            let isMutable: Bool?
        }

        let opening: Int
        let closing: Int
        let initializerStart: Int
        var entries: [Entry] = []
    }

    private struct LocalDestructuringState {
        let tokens: [Token]
        let interner: StringInterner
        var plan: LocalDestructuringPlan?
    }

    // Token codes match LocalDestructuringFFI.decode. Only a plain `_` is a discard.
    private static let readLocalDestructuringToken: ReadToken = { state, index in
        let state = state.assumingMemoryBound(to: LocalDestructuringState.self)
        guard state.pointee.tokens.indices.contains(index) else { return 0 }
        switch state.pointee.tokens[index].kind {
        case .missing: return 1
        case let .identifier(name): return state.pointee.interner.resolve(name) == "_" ? 3 : 2
        case .keyword(.val): return 4
        case .keyword(.var): return 5
        case .backtickedIdentifier, .keyword, .softKeyword: return 2
        case .symbol(.comma): return 6
        case .symbol(.assign): return 7
        case .symbol(.lParen): return 8
        case .symbol(.rParen): return 9
        case .symbol(.lBracket): return 10
        case .symbol(.rBracket): return 11
        case .symbol(.lBrace): return 12
        case .symbol(.rBrace): return 13
        case .symbol(.lessThan): return 14
        case .symbol(.greaterThan): return 15
        default: return 0
        }
    }

    // The header carries absolute bounds. Entry rows carry one-based name indexes and a binding code.
    private static let writeLocalDestructuringRow: WriteLocalDestructuring = { state, first, second, third in
        let state = state.assumingMemoryBound(to: LocalDestructuringState.self)
        if state.pointee.plan == nil {
            state.pointee.plan = LocalDestructuringPlan(opening: first, closing: second, initializerStart: third)
        } else {
            state.pointee.plan?.entries.append(.init(
                name: first == 0 ? nil : first - 1,
                property: second == 0 ? nil : second - 1,
                isMutable: third == 0 ? nil : third == 2
            ))
        }
    }

    private static let readWhereClauseToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        return tokens.indices.contains(index) ? syntaxPolicyTokenCode(tokens[index].kind).rawValue : TokenCode.eof.rawValue
    }

    private static let readLambdaParameterToken: ReadToken = { state, index in
        let scan = Unmanaged<LambdaParameterScanState>.fromOpaque(state).takeUnretainedValue()
        guard scan.tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return tokenCode(scan.tokens[index].kind).rawValue
    }

    private static let emitLambdaParameterRange: EmitLambdaParameterRange = { state, start, finish in
        guard start >= 0, finish >= start else { return }
        let scan = Unmanaged<LambdaParameterScanState>.fromOpaque(state).takeUnretainedValue()
        scan.ranges.append(start ..< finish)
    }

    private static let readStatementBoundaryToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        let token = parser.stream.peek(index - parser.stream.index)
        var code = statementBoundaryTokenCode(token.kind).rawValue
        if parser.hasLeadingNewline(token) { code |= 256 }
        if parser.isIdentifierLike(token.kind) { code |= 512 }
        return code
    }

    private static let readDeclarationDispatchToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        let kind = parser.stream.peek(index - parser.stream.index).kind
        let code: TokenCode = switch kind {
        case .keyword(.class): .classKeyword
        case .keyword(.interface): .interfaceKeyword
        case .keyword(.val), .keyword(.var): .propertyKeyword
        case .keyword(.typealias): .typeAliasKeyword
        case .keyword(.constructor), .softKeyword(.constructor): .constructorKeyword
        case .softKeyword(.get), .softKeyword(.set): .accessorKeyword
        default: statementBoundaryTokenCode(kind)
        }
        return code.rawValue | (parser.isIdentifierLike(kind) ? 512 : 0)
    }

    private static let readSyntaxPolicyToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        let token = parser.stream.peek(index - parser.stream.index)
        let code = syntaxPolicyTokenCode(token.kind).rawValue
        return code | (parser.hasLeadingNewline(token) ? 256 : 0)
    }

    private static let readLabelToken: ReadToken = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        let kind = parser.stream.peek(index - parser.stream.index).kind
        return (kind == .symbol(.at) ? TokenCode.at.rawValue : 0) | (kind.isLabelName ? 512 : 0)
    }

    private struct SyntaxTail {
        let arena: SyntaxArena
        let children: [SyntaxChild]
        let controlFlow: Bool
    }

    private static let readSyntaxTailToken: ReadToken = { state, offset in
        let tail = state.assumingMemoryBound(to: SyntaxTail.self).pointee
        guard tail.children.indices.contains(offset) else { return TokenCode.eof.rawValue }
        let index = tail.children.count - 1 - offset
        guard case let .token(id) = tail.children[index], let token = tail.arena.token(id) else {
            return TokenCode.nonToken.rawValue
        }
        return (tail.controlFlow ? controlFlowTokenCode(token.kind) : syntaxPolicyTokenCode(token.kind)).rawValue
    }

    private static let readBareAccessorChild: ReadToken = { state, index in
        let tail = state.assumingMemoryBound(to: SyntaxTail.self).pointee
        guard tail.children.indices.contains(index) else { return TokenCode.eof.rawValue }
        guard case let .token(id) = tail.children[index], let token = tail.arena.token(id) else {
            return TokenCode.nonToken.rawValue
        }
        switch token.kind {
        case .softKeyword(.get), .softKeyword(.set): return TokenCode.accessorKeyword.rawValue
        default: return tokenCode(token.kind).rawValue
        }
    }

    private static let readFlatControlFlowTailToken: ReadToken = { state, offset in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(offset) else { return TokenCode.eof.rawValue }
        return controlFlowTokenCode(tokens[tokens.count - 1 - offset].kind).rawValue
    }

    private static let readFlatPendingInfixToken: ReadToken = { state, offset in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(offset) else { return TokenCode.eof.rawValue }
        return pendingInfixTokenCode(tokens[tokens.count - 1 - offset].kind)
    }

    private static let readSyntaxPendingInfixToken: ReadToken = { state, offset in
        let tail = state.assumingMemoryBound(to: SyntaxTail.self).pointee
        guard tail.children.indices.contains(offset) else { return TokenCode.eof.rawValue }
        let index = tail.children.count - 1 - offset
        guard case let .token(id) = tail.children[index], let token = tail.arena.token(id) else {
            return TokenCode.nonToken.rawValue
        }
        return pendingInfixTokenCode(token.kind)
    }

    private static let recordCache: RecordCache = { state, start, end, declares in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        for index in start ..< end {
            parser.modifierDeclarationLookahead[index] = declares != 0
        }
    }

    private static let recordTypeArgumentCache: RecordCache = { state, start, end, declares in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        for index in start ..< end {
            parser.typeArgumentModifierLookahead[index] = declares != 0
        }
    }

    private static let reportBudget: ReportBudget = { state, index in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        parser.reportDeclarationLookaheadBudget(at: index - parser.stream.index)
    }

    private static let recordGenuineCache: RecordCache = { state, start, end, declares in
        let parser = Unmanaged<KotlinParser>.fromOpaque(state).takeUnretainedValue()
        for index in start ..< end {
            parser.genuineDeclarationLookahead[index] = declares != 0
        }
    }

    private static let bindings: Bindings? = {
        #if os(macOS)
        let library = "liblean_parser.dylib"
        #else
        let library = "liblean_parser.so"
        #endif
        let embedded = Bundle.module
        // SwiftPM can retain an older copy of the resource bundle inside an incremental XCTest build.
        let sibling = Bundle(url: Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent(embedded.bundleURL.lastPathComponent))
        for bundle in [embedded, sibling].compactMap({ $0 }) {
            guard let directory = bundle.resourceURL?.appendingPathComponent("LeanParserResources"),
                  let stamp = try? String(contentsOf: directory.appendingPathComponent(".build-id"), encoding: .utf8),
                  stamp == LeanParserBuildIdentity.fingerprint + "\n",
                  let handle = dlopen(directory.appendingPathComponent(library).path, RTLD_NOW | RTLD_LOCAL)
            else {
                continue
            }
            guard let initialize = dlsym(handle, "kswiftk_lean_parser_init"),
                  let parseFile = dlsym(handle, "kswiftk_lean_parser_parse_file"),
                  let canStart = dlsym(handle, "kswiftk_lean_parser_can_start_type_arguments"),
                  let functionParameterBoundary = dlsym(handle, "kswiftk_lean_parser_function_parameter_boundary"),
                  let defaultValueSeparator = dlsym(handle, "kswiftk_lean_parser_default_value_separator"),
                  let scanStringLiteral = dlsym(handle, "kswiftk_lean_parser_scan_string_literal"),
                  let localDestructuring = dlsym(handle, "kswiftk_lean_parser_local_destructuring"),
                  let lookahead = dlsym(handle, "kswiftk_lean_parser_run_lookahead"),
                  let declarationVisibilityPlan = dlsym(handle, "kswiftk_lean_parser_declaration_visibility"),
                  let accessorVisibilityViolations = dlsym(handle, "kswiftk_lean_parser_accessor_visibility"),
                  let classifyBeforeNewline = dlsym(handle, "kswiftk_lean_parser_classify_before_newline"),
                  let classifySplitOnNewline = dlsym(handle, "kswiftk_lean_parser_classify_split_on_newline"),
                  let classifyStatementStop = dlsym(handle, "kswiftk_lean_parser_classify_statement_stop"),
                  let dispatchControlFlowBody = dlsym(handle, "kswiftk_lean_parser_dispatch_control_flow_body"),
                  let scanUnicodeEscape = dlsym(handle, "kswiftk_lean_parser_scan_unicode_escape"),
                  let scanUTF8Scalar = dlsym(handle, "kswiftk_lean_parser_scan_utf8_scalar"),
                  let scan = dlsym(handle, "kswiftk_lean_parser_scan"),
                  let declarationPrefix = dlsym(handle, "kswiftk_lean_parser_declaration_prefix"),
                  let blockDispatch = dlsym(handle, "kswiftk_lean_parser_block_dispatch"),
                  let annotationPrefix = dlsym(handle, "kswiftk_lean_parser_annotation_prefix"),
                  let propertyAccessor = dlsym(handle, "kswiftk_lean_parser_property_accessor"),
                  let scanGroup = dlsym(handle, "kswiftk_lean_parser_scan_group"),
                  let calleeEntryKey = dlsym(handle, "kswiftk_lean_parser_callee_entry_key"),
                  let calleePrimitiveAlias = dlsym(handle, "kswiftk_lean_parser_callee_primitive_alias"),
                  let wasmBranchDepth = dlsym(handle, "kswiftk_lean_parser_wasm_branch_depth"),
                  let coroutineLiveness = dlsym(handle, "kswiftk_lean_coroutine_liveness"),
                  let recognizeSymbol = dlsym(handle, "kswiftk_lean_parser_symbol_recognition"),
                  let recognizeIdentifier = dlsym(handle, "kswiftk_lean_parser_identifier_recognition"),
                  let scanTrivia = dlsym(handle, "kswiftk_lean_parser_lexer_trivia"),
                  let gcRootFramePlan = dlsym(handle, "kswiftk_lean_gc_root_frame_plan"),
                  let decodeIntegerLiteral = dlsym(handle, "kswiftk_lean_parser_integer_literal"),
                  let encodeUnsignedLEB128 = dlsym(handle, "kswiftk_lean_parser_leb128_unsigned"),
                  let encodeSignedLEB128 = dlsym(handle, "kswiftk_lean_parser_leb128_signed"),
                  let placeWasmStaticData = dlsym(handle, "kswiftk_lean_parser_wasm_static_data_place"),
                  let finishWasmStaticData = dlsym(handle, "kswiftk_lean_parser_wasm_static_data_finish"),
                  let encodeModifiedUTF8 = dlsym(handle, "kswiftk_lean_parser_jvm_mutf8_encode"),
                  let decodeModifiedUTF8 = dlsym(handle, "kswiftk_lean_parser_jvm_mutf8_decode"),
                  let controlFlowBlocks = dlsym(handle, "kswiftk_lean_parser_control_flow_blocks"),
                  let coroutineReachability = dlsym(handle, "kswiftk_lean_parser_coroutine_reachability"),
                  let kirReadPlan = dlsym(handle, "kswiftk_lean_parser_kir_read_plan"),
                  let computeBlockNormalization = dlsym(handle, "kswiftk_lean_parser_blocknorm"),
                  let computeTailrecPlan = dlsym(handle, "kswiftk_lean_parser_tailrec"),
                  let computeConstructorDelegation = dlsym(handle, "kswiftk_lean_parser_constructor_delegation"),
                  let gcRootClearance = dlsym(handle, "kswiftk_lean_parser_gcroot_clearance"),
                  let computeStackMapFrames = dlsym(handle, "kswiftk_lean_parser_stackmap_frames"),
                  let placeJVMConstant = dlsym(handle, "kswiftk_lean_parser_jvm_constant_pool_place"),
                  let virtualCallPlan = dlsym(handle, "kswiftk_lean_parser_vcall_plan"),
                  let signatureVariancePrefix = dlsym(handle, "kswiftk_lean_parser_signature_variance_prefix"),
                  let suspendArgumentReshape = dlsym(handle, "kswiftk_lean_parser_suspend_argument_reshape"),
                  let verificationTypeTag = dlsym(handle, "kswiftk_lean_parser_verification_type_tag"),
                  let jvmNumericConversion = dlsym(handle, "kswiftk_lean_parser_jvm_numeric_conversion"),
                  let jvmNarrowingOpcode = dlsym(handle, "kswiftk_lean_parser_jvm_narrowing_opcode"),
                  let valueClassCarrier = dlsym(handle, "kswiftk_lean_parser_value_class_carrier"),
                  let evaluateConstantInteger = dlsym(handle, "kswiftk_lean_parser_constant_integer"),
                  let adaptedReferenceRouting = dlsym(handle, "kswiftk_lean_parser_adapted_reference_routing"),
                  let defaultMaskLayout = dlsym(handle, "kswiftk_lean_parser_default_mask_layout"),
                  let composeMaskPlan = dlsym(handle, "kswiftk_lean_parser_compose_mask_plan"),
                  let propagateConstraintBounds = dlsym(handle, "kswiftk_lean_parser_propagate_constraint_bounds"),
                  let selectOverload = dlsym(handle, "kswiftk_lean_parser_select_overload"),
                  let explicitAnnotationUsageSite = dlsym(handle, "kswiftk_lean_parser_explicit_annotation_usage_site"),
                  let overrideDefaultProvider = dlsym(handle, "kswiftk_lean_parser_override_default_provider"),
                  let interfaceMethodSelection = dlsym(handle, "kswiftk_lean_parser_interface_method_selection"),
                  let methodDescriptor = dlsym(handle, "kswiftk_lean_parser_method_descriptor"),
                  let deflateHuffman = dlsym(handle, "kswiftk_lean_parser_deflate_huffman"),
                  let wasmControlFlowIntervals = dlsym(handle, "kswiftk_lean_parser_wasm_control_flow_intervals"),
                  let signatureClassRefs = dlsym(handle, "kswiftk_lean_parser_signature_class_refs"),
                  let decodeKotlinMetadata = dlsym(handle, "kswiftk_lean_parser_kotlin_metadata"),
                  let compareMavenVersions = dlsym(handle, "kswiftk_lean_parser_compare_maven_versions"),
                  let inlineBudget = dlsym(handle, "kswiftk_lean_parser_inline_budget"),
                  let inlineLabels = dlsym(handle, "kswiftk_lean_parser_inline_labels"),
                  let integerNarrowingPlan = dlsym(handle, "kswiftk_lean_parser_integer_narrowing_plan"),
                  let valueClassReadPlan = dlsym(handle, "kswiftk_lean_parser_valueclass_read_plan"),
                  let propertyAccessorSlots = dlsym(handle, "kswiftk_lean_parser_propaccessor_slots"),
                  let finallyCleanupPlan = dlsym(handle, "kswiftk_lean_parser_finally_cleanup"),
                  let externalPhysicalSignature = dlsym(handle, "kswiftk_lean_parser_externsig"),
                  let physicalRepr = dlsym(handle, "kswiftk_lean_parser_physical_repr"),
                  let physicalFieldIndex = dlsym(handle, "kswiftk_lean_parser_physical_field_index"),
                  let gcFrameExit = dlsym(handle, "kswiftk_lean_parser_gcframe_exit"),
                  let closureCaptureDecision = dlsym(handle, "kswiftk_lean_parser_closure_capture_decision"),
                  let coroutineResumeDecision = dlsym(handle, "kswiftk_lean_parser_coroutine_resume_decision"),
                  let nullAssertDecision = dlsym(handle, "kswiftk_lean_parser_nullassert_decision"),
                  let projectionCompositionTable = dlsym(handle, "kswiftk_lean_parser_projection_composition_table"),
                  let lambdaParameterRanges = dlsym(handle, "kswiftk_lean_parser_lambda_parameter_ranges"),
                  let compareOverrideVisibility = dlsym(handle, "kswiftk_lean_parser_compare_override_visibility"),
                  unsafeBitCast(initialize, to: Initialize.self)() == 1
            else {
                return nil
            }
            return Bindings(
                parseFile: unsafeBitCast(parseFile, to: ParseFile.self),
                canStart: unsafeBitCast(canStart, to: CanStart.self),
                functionParameterBoundary: unsafeBitCast(functionParameterBoundary, to: FunctionParameterBoundary.self),
                defaultValueSeparator: unsafeBitCast(defaultValueSeparator, to: DefaultValueSeparatorScan.self),
                scanStringLiteral: unsafeBitCast(scanStringLiteral, to: ScanStringLiteral.self),
                localDestructuring: unsafeBitCast(localDestructuring, to: ScanLocalDestructuring.self),
                lookahead: unsafeBitCast(lookahead, to: Lookahead.self),
                declarationVisibilityPlan: unsafeBitCast(declarationVisibilityPlan, to: DeclarationVisibilityPlan.self),
                accessorVisibilityViolations: unsafeBitCast(accessorVisibilityViolations, to: AccessorVisibilityViolations.self),
                classifyBeforeNewline: unsafeBitCast(classifyBeforeNewline, to: ClassifyToken.self),
                classifySplitOnNewline: unsafeBitCast(classifySplitOnNewline, to: ClassifyToken.self),
                classifyStatementStop: unsafeBitCast(classifyStatementStop, to: ClassifyBoundary.self),
                dispatchControlFlowBody: unsafeBitCast(dispatchControlFlowBody, to: ClassifyToken.self),
                scanUnicodeEscape: unsafeBitCast(scanUnicodeEscape, to: ScanUnicodeEscape.self),
                scanUTF8Scalar: unsafeBitCast(scanUTF8Scalar, to: ScanUTF8Scalar.self),
                scan: unsafeBitCast(scan, to: Scan.self),
                declarationPrefix: unsafeBitCast(declarationPrefix, to: FlaggedScan.self),
                blockDispatch: unsafeBitCast(blockDispatch, to: FlaggedScan.self),
                annotationPrefix: unsafeBitCast(annotationPrefix, to: ScanAnnotationPrefix.self),
                propertyAccessor: unsafeBitCast(propertyAccessor, to: FlaggedScan.self),
                scanGroup: unsafeBitCast(scanGroup, to: ScanGroup.self),
                calleeEntryKey: unsafeBitCast(calleeEntryKey, to: CalleeEntryKey.self),
                calleePrimitiveAlias: unsafeBitCast(calleePrimitiveAlias, to: CalleePrimitiveAlias.self),
                wasmBranchDepth: unsafeBitCast(wasmBranchDepth, to: WasmBranchDepth.self),
                coroutineLiveness: unsafeBitCast(coroutineLiveness, to: CoroutineLiveness.self),
                recognizeSymbol: unsafeBitCast(recognizeSymbol, to: RecognizeSymbol.self),
                recognizeIdentifier: unsafeBitCast(recognizeIdentifier, to: RecognizeIdentifier.self),
                scanTrivia: unsafeBitCast(scanTrivia, to: ScanTrivia.self),
                gcRootFramePlan: unsafeBitCast(gcRootFramePlan, to: GCRootFramePlan.self),
                decodeIntegerLiteral: unsafeBitCast(decodeIntegerLiteral, to: DecodeIntegerLiteral.self),
                encodeUnsignedLEB128: unsafeBitCast(encodeUnsignedLEB128, to: EncodeLEB128.self),
                encodeSignedLEB128: unsafeBitCast(encodeSignedLEB128, to: EncodeLEB128.self),
                placeWasmStaticData: unsafeBitCast(placeWasmStaticData, to: PlaceWasmStaticData.self),
                finishWasmStaticData: unsafeBitCast(finishWasmStaticData, to: FinishWasmStaticData.self),
                encodeModifiedUTF8: unsafeBitCast(encodeModifiedUTF8, to: EncodeModifiedUTF8.self),
                decodeModifiedUTF8: unsafeBitCast(decodeModifiedUTF8, to: DecodeModifiedUTF8.self),
                controlFlowBlocks: unsafeBitCast(controlFlowBlocks, to: WordPlan.self),
                coroutineReachability: unsafeBitCast(coroutineReachability, to: WordPlan.self),
                kirReadPlan: unsafeBitCast(kirReadPlan, to: WordPlan.self),
                computeBlockNormalization: unsafeBitCast(computeBlockNormalization, to: ComputeBlockNormalization.self),
                computeTailrecPlan: unsafeBitCast(computeTailrecPlan, to: ComputeTailrecPlan.self),
                computeConstructorDelegation: unsafeBitCast(computeConstructorDelegation, to: ComputeConstructorDelegation.self),
                gcRootClearance: unsafeBitCast(gcRootClearance, to: GCRootClearance.self),
                computeStackMapFrames: unsafeBitCast(computeStackMapFrames, to: ComputeStackMapFrames.self),
                placeJVMConstant: unsafeBitCast(placeJVMConstant, to: PlaceJVMConstant.self),
                virtualCallPlan: unsafeBitCast(virtualCallPlan, to: ComputeVirtualCallPlan.self),
                signatureVariancePrefix: unsafeBitCast(signatureVariancePrefix, to: ComputeSignatureVariancePrefix.self),
                suspendArgumentReshape: unsafeBitCast(suspendArgumentReshape, to: ComputeSuspendArgumentReshape.self),
                verificationTypeTag: unsafeBitCast(verificationTypeTag, to: ComputeVerificationTypeTag.self),
                jvmNumericConversion: unsafeBitCast(jvmNumericConversion, to: JVMNumericConversion.self),
                jvmNarrowingOpcode: unsafeBitCast(jvmNarrowingOpcode, to: JVMNarrowingOpcode.self),
                valueClassCarrier: unsafeBitCast(valueClassCarrier, to: ComputeValueClassCarrier.self),
                evaluateConstantInteger: unsafeBitCast(evaluateConstantInteger, to: EvaluateConstantInteger.self),
                adaptedReferenceRouting: unsafeBitCast(adaptedReferenceRouting, to: ComputeAdaptedReferenceRouting.self),
                defaultMaskLayout: unsafeBitCast(defaultMaskLayout, to: ComputeDefaultMaskLayout.self),
                composeMaskPlan: unsafeBitCast(composeMaskPlan, to: ComputeComposeMaskPlan.self),
                propagateConstraintBounds: unsafeBitCast(propagateConstraintBounds, to: PropagateConstraintBounds.self),
                selectOverload: unsafeBitCast(selectOverload, to: SelectOverload.self),
                explicitAnnotationUsageSite: unsafeBitCast(explicitAnnotationUsageSite, to: RouteAnnotationUseSite.self),
                overrideDefaultProvider: unsafeBitCast(overrideDefaultProvider, to: ComputeOverrideDefaultProvider.self),
                overrideDefaultProviderBatch: dlsym(handle, "kswiftk_lean_batch_override_default_provider").map {
                    unsafeBitCast($0, to: LeanBatchCall.EntryPoint.self)
                },
                interfaceMethodSelection: unsafeBitCast(interfaceMethodSelection, to: ComputeInterfaceMethodSelection.self),
                methodDescriptor: unsafeBitCast(methodDescriptor, to: MethodDescriptor.self),
                deflateHuffman: unsafeBitCast(deflateHuffman, to: ComputeDeflateHuffman.self),
                wasmControlFlowIntervals: unsafeBitCast(wasmControlFlowIntervals, to: ComputeWasmControlFlowIntervals.self),
                signatureClassRefs: unsafeBitCast(signatureClassRefs, to: ComputeSignatureClassRefs.self),
                decodeKotlinMetadata: unsafeBitCast(decodeKotlinMetadata, to: DecodeKotlinMetadata.self),
                compareMavenVersions: unsafeBitCast(compareMavenVersions, to: CompareMavenVersions.self),
                inlineBudget: unsafeBitCast(inlineBudget, to: InlineBudget.self),
                inlineLabels: unsafeBitCast(inlineLabels, to: InlineLabels.self),
                integerNarrowingPlan: unsafeBitCast(integerNarrowingPlan, to: IntegerNarrowingPlan.self),
                valueClassReadPlan: unsafeBitCast(valueClassReadPlan, to: ValueClassReadPlan.self),
                propertyAccessorSlots: unsafeBitCast(propertyAccessorSlots, to: PropertyAccessorSlots.self),
                finallyCleanupPlan: unsafeBitCast(finallyCleanupPlan, to: FinallyCleanupPlan.self),
                externalPhysicalSignature: unsafeBitCast(externalPhysicalSignature, to: ExternalPhysicalSignature.self),
                physicalRepr: unsafeBitCast(physicalRepr, to: PhysicalRepr.self),
                physicalFieldIndex: unsafeBitCast(physicalFieldIndex, to: PhysicalFieldIndex.self),
                gcFrameExit: unsafeBitCast(gcFrameExit, to: GCFrameExit.self),
                closureCaptureDecision: unsafeBitCast(closureCaptureDecision, to: ClosureCaptureDecision.self),
                coroutineResumeDecision: unsafeBitCast(coroutineResumeDecision, to: CoroutineResumeDecision.self),
                nullAssertDecision: unsafeBitCast(nullAssertDecision, to: NullAssertDecision.self),
                projectionCompositionTable: unsafeBitCast(projectionCompositionTable, to: ProjectionCompositionTable.self),
                lambdaParameterRanges: unsafeBitCast(lambdaParameterRanges, to: ScanLambdaParameterRanges.self),
                compareOverrideVisibility: unsafeBitCast(compareOverrideVisibility, to: CompareOverrideVisibility.self)
            )
        }
        return nil
    }()

    static func evaluateConstantInteger(width: UInt8, operation: UInt8, lhs: Int64, rhs: Int64) -> Int64? {
        guard let bindings else {
            preconditionFailure("Lean constant integer arithmetic is unavailable")
        }
        var output: UInt64 = 0
        let status = bindings.evaluateConstantInteger(
            width, operation, UInt64(bitPattern: lhs), UInt64(bitPattern: rhs), &output
        )
        switch status {
        case 0: return nil
        case 1: return Int64(bitPattern: output)
        default: preconditionFailure("Unable to initialize Lean for constant integer arithmetic")
        }
    }

    static func declarationVisibilityPlan(_ modifiers: UInt8) -> UInt64 {
        guard let output = bindings?.declarationVisibilityPlan(modifiers), output != UInt64.max else {
            preconditionFailure("Lean declaration visibility is unavailable")
        }
        return output
    }

    static func accessorVisibilityViolations(_ property: UInt8, _ getter: UInt8, _ setter: UInt8) -> UInt8 {
        guard let output = bindings?.accessorVisibilityViolations(property, getter, setter), output <= 3 else {
            preconditionFailure("Lean accessor visibility is unavailable")
        }
        return output
    }

    static func computeCoroutineLiveness(
        successors: [[UInt]],
        uses: [[UInt]],
        defs: [[UInt]],
        variableCount: Int
    ) -> (liveIn: [[UInt]], liveOut: [[UInt]])? {
        guard let bindings,
              let instructionCount = UInt(exactly: successors.count),
              let variableCountWord = UInt(exactly: variableCount),
              uses.count == successors.count,
              defs.count == successors.count
        else { return nil }
        let successorRows = FlatLivenessRows(successors)
        let useRows = FlatLivenessRows(uses)
        let defRows = FlatLivenessRows(defs)
        let (roundedVariableCount, additionOverflow) = variableCountWord.addingReportingOverflow(63)
        guard !additionOverflow else { return nil }
        guard let wordCount = Int(exactly: roundedVariableCount / 64) else { return nil }
        let (outputCount, outputOverflow) = successors.count.multipliedReportingOverflow(by: wordCount)
        guard !outputOverflow else { return nil }
        var liveInWords = Array(repeating: UInt64(0), count: outputCount)
        var liveOutWords = Array(repeating: UInt64(0), count: outputCount)
        let result = successorRows.offsets.withUnsafeBufferPointer { successorOffsets in
            successorRows.values.withUnsafeBufferPointer { successorValues in
                useRows.offsets.withUnsafeBufferPointer { useOffsets in
                    useRows.values.withUnsafeBufferPointer { useValues in
                        defRows.offsets.withUnsafeBufferPointer { defOffsets in
                            defRows.values.withUnsafeBufferPointer { defValues in
                                liveInWords.withUnsafeMutableBufferPointer { liveIn in
                                    liveOutWords.withUnsafeMutableBufferPointer { liveOut in
                                        bindings.coroutineLiveness(
                                            successorOffsets.baseAddress,
                                            successorValues.baseAddress,
                                            useOffsets.baseAddress,
                                            useValues.baseAddress,
                                            defOffsets.baseAddress,
                                            defValues.baseAddress,
                                            liveIn.baseAddress,
                                            liveOut.baseAddress,
                                            instructionCount,
                                            variableCountWord
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        guard result == 1 else { return nil }
        func decode(_ words: [UInt64]) -> [[UInt]] {
            successors.indices.map { instruction in
                (0 ..< variableCount).compactMap { variable in
                    let wordOffset = instruction * wordCount
                    let wordIndex = wordOffset + variable / 64
                    let bitOffset = UInt64(variable % 64)
                    let word = words[wordIndex]
                    let mask = UInt64(1) << bitOffset
                    return word & mask == 0 ? nil : UInt(variable)
                }
            }
        }
        return (decode(liveInWords), decode(liveOutWords))
    }

    static func externalCalleeEntryKey(

        rawKey: UInt64,

        canonicalStringLengthKey: UInt64,

        kind: UInt64,

        argumentCount: Int

    ) -> UInt64? {

        guard let bindings, let argumentCount = UInt64(exactly: argumentCount) else { return nil }

        return bindings.calleeEntryKey(rawKey, canonicalStringLengthKey, kind, argumentCount)

    }

    static func externalCalleePrimitiveAlias(kind: UInt64, hasValidResolvedSymbol: Bool) -> UInt64? {

        guard let bindings else { return nil }

        return bindings.calleePrimitiveAlias(kind, hasValidResolvedSymbol ? 1 : 0)

    }

    static func wasmBranchDepth(for label: Int32, in activeStack: [Int32]) throws -> Int? {
        guard let bindings else { throw WasmBranchDepthFailure.runtimeUnavailable }
        var encoded: UInt64 = 0
        let status = activeStack.withUnsafeBufferPointer {
            bindings.wasmBranchDepth($0.baseAddress, $0.count, UInt32(bitPattern: label), &encoded)
        }
        switch status {
        case 0:
            return nil
        case 1:
            guard encoded > 0, let depth = Int(exactly: encoded - 1) else {
                throw WasmBranchDepthFailure.runtimeUnavailable
            }
            return depth
        default:
            throw WasmBranchDepthFailure.runtimeUnavailable
        }
    }

    static func recognizeSymbol(
        _ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8, _ fifth: UInt8,
        count: UInt8
    ) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.recognizeSymbol(first, second, third, fourth, fifth, count)
    }

    static func recognizeIdentifier(_ source: UnsafeBufferPointer<UInt8>) -> UInt64? {
        guard let bindings, let base = source.baseAddress else { return nil }
        return bindings.recognizeIdentifier(base, source.count)
    }

    enum TriviaKind: UInt8 {
        case stop = 0
        case spaces = 1
        case tabs = 2
        case newline = 3
        case shebang = 4
        case lineComment = 5
        case blockComment = 6
    }

    static func scanTrivia(_ source: Data, at start: Int) -> (kind: TriviaKind, end: Int)? {
        guard let bindings else { return nil }
        return source.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return nil }
            let result = bindings.scanTrivia(base, buffer.count, start)
            guard let kind = TriviaKind(rawValue: UInt8(result & 7)) else { return nil }
            let end = Int(result >> 3)
            switch kind {
            case .stop, .blockComment:
                guard end == start else { return nil }
            default:
                guard start < end, end <= buffer.count else { return nil }
            }
            return (kind, end)
        }
    }

    static func gcRootFrameSlots(
        parameterIndices: [Int],
        expressionIDs: [Int32]
    ) -> (parameterSlots: [Int], expressionSlots: [Int])? {
        guard let bindings,
              parameterIndices.allSatisfy({ $0 >= 0 && UInt64($0) <= UInt64(UInt32.max) })
        else { return nil }
        let parameterValues = parameterIndices.map { UInt32($0) }
        let expressionValues = expressionIDs.map { UInt32(bitPattern: $0) }
        var parameterAssignments = Array(repeating: UInt64.max, count: parameterValues.count)
        var expressionAssignments = Array(repeating: UInt64.max, count: expressionValues.count)
        let result = parameterValues.withUnsafeBufferPointer { parameters in
            expressionValues.withUnsafeBufferPointer { expressions in
                parameterAssignments.withUnsafeMutableBufferPointer { parameterOutput in
                    expressionAssignments.withUnsafeMutableBufferPointer { expressionOutput in
                        bindings.gcRootFramePlan(
                            parameters.baseAddress, parameters.count,
                            expressions.baseAddress, expressions.count,
                            parameterOutput.baseAddress, expressionOutput.baseAddress
                        )
                    }
                }
            }
        }
        guard result == 1 else { return nil }

        func decodeSlots(
            _ assignments: [UInt64], targets: [UInt32], offset: Int, totalCount: Int
        ) -> [Int]? {
            guard assignments.count == targets.count else { return nil }
            var slots: [Int] = []
            slots.reserveCapacity(assignments.count)
            for (ordinal, word) in assignments.enumerated() {
                let target = UInt32(truncatingIfNeeded: word >> 32)
                let slotWord = UInt32(truncatingIfNeeded: word)
                guard target == targets[ordinal], let slot = Int(exactly: slotWord),
                      slot == offset + ordinal, slot < totalCount
                else { return nil }
                slots.append(slot)
            }
            return slots
        }

        let totalCount = parameterValues.count + expressionValues.count
        guard let parameterSlots = decodeSlots(
            parameterAssignments, targets: parameterValues, offset: 0, totalCount: totalCount
        ), let expressionSlots = decodeSlots(
            expressionAssignments, targets: expressionValues,
            offset: parameterValues.count, totalCount: totalCount
        ) else { return nil }
        return (parameterSlots, expressionSlots)
    }

    private static func encodeLEB128(
        _ value: UInt64, encoder: (Bindings) -> EncodeLEB128
    ) -> [UInt8]? {
        guard let bindings else { return nil }
        var bytes = Array(repeating: UInt8(0), count: 10)
        let count = bytes.withUnsafeMutableBufferPointer { buffer in
            encoder(bindings)(value, buffer.baseAddress!, buffer.count)
        }
        guard bytes.indices.contains(count - 1) else { return nil }
        return Array(bytes.prefix(count))
    }

    static func gcRootClearancePlan(_ input: [UInt64], candidateCount: Int) -> [UInt64]? {
        guard let bindings, candidateCount >= 0, candidateCount <= Int.max - 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: candidateCount + 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.gcRootClearance(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    enum IntegerLiteralKind: UInt8 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case intMinOperand = 4
    }

    enum IntegerLiteralResult {
        case int(Int64)
        case long(Int64)
        case uint(UInt64)
        case ulong(UInt64)
        case invalidMagnitude
        case signedOverflow
        case intMinOperand(Bool)
    }

    static func decodeIntegerLiteral(_ text: String, as kind: IntegerLiteralKind) -> IntegerLiteralResult? {
        guard let bindings else { return nil }
        var text = text
        var bits: UInt64 = 0
        let tag = text.withUTF8 {
            bindings.decodeIntegerLiteral($0.baseAddress, $0.count, kind.rawValue, &bits)
        }
        switch tag {
        case 0: return .int(Int64(bitPattern: bits))
        case 1: return .long(Int64(bitPattern: bits))
        case 2: return .uint(bits)
        case 3: return .ulong(bits)
        case 4: return .invalidMagnitude
        case 5: return .signedOverflow
        case 6: return .intMinOperand(true)
        case 7: return .intMinOperand(false)
        default: return nil
        }
    }

    static func unsignedLEB128(_ value: UInt64) -> [UInt8]? {
        encodeLEB128(value, encoder: \.encodeUnsignedLEB128)
    }

    static func signedLEB128(_ value: Int64) -> [UInt8]? {
        encodeLEB128(UInt64(bitPattern: value), encoder: \.encodeSignedLEB128)
    }

    static func placeWasmStaticData(cursor: UInt64, length: UInt64) -> UInt64? {
        bindings?.placeWasmStaticData(cursor, length)
    }

    static func finishWasmStaticData(cursor: UInt64) -> UInt64? {
        bindings?.finishWasmStaticData(cursor)
    }

    // The FFI returns output counts in the u2 range and rejection details above it.
    private static let modifiedUTF8Rejected = UInt64(UInt16.max) + 1

    static func encodeModifiedUTF8(_ units: [UInt16]) throws -> [UInt8] {
        guard let bindings else { throw JVMModifiedUTF8.Failure.bridgeUnavailable }
        let limit = Int(UInt16.max)
        let capacity = units.count <= limit ? min(units.count * 3, limit) : 0
        return try Array(unsafeUninitializedCapacity: capacity) { output, initializedCount in
            let count = units.withUnsafeBufferPointer { input in
                bindings.encodeModifiedUTF8(input.baseAddress, input.count, output.baseAddress, output.count)
            }
            if count == modifiedUTF8Rejected { throw JVMModifiedUTF8.Failure.lengthLimit }
            guard count <= UInt64(output.count) else { throw JVMModifiedUTF8.Failure.bridgeUnavailable }
            initializedCount = Int(count)
        }
    }

    static func decodeModifiedUTF8(_ bytes: UnsafeBufferPointer<UInt8>) throws -> [UInt16] {
        guard let bindings else { throw JVMModifiedUTF8.Failure.bridgeUnavailable }
        return try Array(unsafeUninitializedCapacity: bytes.count) { output, initializedCount in
            let count = bindings.decodeModifiedUTF8(bytes.baseAddress, bytes.count, output.baseAddress, output.count)
            if count > modifiedUTF8Rejected, count - modifiedUTF8Rejected <= UInt64(bytes.count) {
                throw JVMModifiedUTF8.Failure.malformed(consumed: Int(count - modifiedUTF8Rejected))
            }
            guard count < modifiedUTF8Rejected, count <= UInt64(output.count) else {
                throw JVMModifiedUTF8.Failure.bridgeUnavailable
            }
            initializedCount = Int(count)
        }
    }

    static func controlFlowBlocks(_ input: [UInt64]) -> [UInt64]? {
        guard let bindings, let instructionWord = input.first,
              let instructionCount = Int(exactly: instructionWord),
              instructionCount <= (Int.max - 2) / 5,
              input.count == 1 + instructionCount * 2
        else { return nil }
        var output = Array(repeating: UInt64.max, count: 2 + instructionCount * 5)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.controlFlowBlocks(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func coroutineReachableBlockOrder(_ successors: [[Int]]) -> [Int]? {
        guard let bindings else { return nil }
        var input = [UInt64(successors.count)]
        for row in successors {
            input.append(UInt64(row.count))
            for target in row {
                guard let word = UInt64(exactly: target) else { return nil }
                input.append(word)
            }
        }

        var output = Array(repeating: UInt64.max, count: max(1, successors.count))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.coroutineReachability(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count <= UInt64(successors.count) else { return nil }
        if successors.isEmpty { return [] }
        guard count > 0, output[0] == 0 else { return nil }

        var order: [Int] = []
        order.reserveCapacity(Int(count))
        var previous = -1
        for block in output.prefix(Int(count)) {
            guard block < UInt64(successors.count), Int(block) > previous else { return nil }
            previous = Int(block)
            order.append(previous)
        }
        return order
    }

    static func kirReadPlan(_ input: [UInt64]) throws -> [UInt64] {
        guard let bindings else { throw LeanKIRReadPlan.Failure.runtimeUnavailable }
        guard !input.isEmpty, input.count <= Int.max / 2 else { throw LeanKIRReadPlan.Failure.invalidTable }
        var output = Array(repeating: UInt64.max, count: input.count * 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.kirReadPlan(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count > 0, count <= UInt64(output.count) else { throw LeanKIRReadPlan.Failure.invalidTable }
        return Array(output.prefix(Int(count)))
    }

    static func blockNormalizationPlan(kinds: [UInt8]) -> [Int]? {
        guard let bindings else { return nil }
        let inputKinds = kinds.isEmpty ? [UInt8(0)] : kinds
        var output = Array(repeating: UInt64.max, count: kinds.count + 1)
        let count = inputKinds.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { entries in
                bindings.computeBlockNormalization(input.baseAddress!, kinds.count, entries.baseAddress!, entries.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(kinds.count + 1) else { return nil }
        var plan: [Int] = []
        plan.reserveCapacity(Int(count))
        for rawEntry in output.prefix(Int(count)) {
            guard rawEntry <= UInt64(kinds.count) else { return nil }
            plan.append(Int(rawEntry))
        }
        return plan
    }

    static func tailrecPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.computeTailrecPlan(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func placeJVMConstant(occupied: UInt16, existing: UInt16, tag: UInt8) -> UInt32? {
        bindings?.placeJVMConstant(occupied, existing, tag)
    }

    enum ConstructorDelegationDiagnostic: UInt8 {
        case none = 0
        case missingSuperclass = 1
        case delegationCycle = 2
    }

    static func constructorDelegationDiagnostics(
        hasPrimarySyntax: Bool,
        hasSuperclass: Bool,
        kinds: [ConstructorDelegationKind?]
    ) -> [ConstructorDelegationDiagnostic]? {
        guard let bindings else { return nil }
        let input: [UInt8] = kinds.map {
            switch $0 {
            case nil: 0
            case .this: 1
            case .super_: 2
            }
        }
        var output = Array(repeating: UInt8.max, count: input.count)
        let success = input.withUnsafeBufferPointer { kinds in
            output.withUnsafeMutableBufferPointer { diagnostics in
                bindings.computeConstructorDelegation(
                    kinds.baseAddress, kinds.count, hasPrimarySyntax ? 1 : 0, hasSuperclass ? 1 : 0,
                    diagnostics.baseAddress
                )
            }
        }
        guard success == 1 else { return nil }
        let plan = output.compactMap(ConstructorDelegationDiagnostic.init(rawValue:))
        return plan.count == output.count ? plan : nil
    }

    static func stackMapFrames(_ pcs: [UInt64]) -> [(pc: Int, delta: Int)]? {
        guard let bindings else { return nil }
        if pcs.isEmpty { return [] }
        var output = Array(repeating: UInt64.max, count: pcs.count * 2)
        let count = pcs.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { frames in
                bindings.computeStackMapFrames(input.baseAddress!, pcs.count, frames.baseAddress!, pcs.count)
            }
        }
        guard count == pcs.count else { return nil }
        var frames: [(pc: Int, delta: Int)] = []
        frames.reserveCapacity(count)
        for index in 0..<count {
            let pc = output[index * 2]
            let delta = output[index * 2 + 1]
            guard pc <= UInt64(Int.max), delta <= UInt64(Int.max) else { return nil }
            frames.append((pc: Int(pc), delta: Int(delta)))
        }
        return frames
    }

    static func propertyAccessorSlotPlan(_ input: [UInt64], propertyCount: Int) -> [UInt64]? {
        guard let bindings, propertyCount >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: 1 + propertyCount * 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.propertyAccessorSlots(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }


    static func finallyCleanupPlan(_ input: [UInt64]) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: max(input.count, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.finallyCleanupPlan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func virtualCallPlan(_ input: [UInt64], argumentCount: Int) -> [UInt64]? {
        guard let bindings, input.count == 5 else { return nil }
        var output = Array(repeating: UInt64.max, count: argumentCount + 5)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.virtualCallPlan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func interfaceMethodSelection(_ input: [UInt64], keyCount: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: max(keyCount, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.interfaceMethodSelection(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func suspendArgumentReshape(argCount: Int, masks: Int) -> [Int]? {
        guard let bindings else { return nil }
        let input: [UInt64] = [UInt64(argCount), UInt64(masks)]
        var output = Array(repeating: UInt64.max, count: max(argCount + 1, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.suspendArgumentReshape(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count))).map(Int.init)
    }

    static func jvmNumericConversion(source: UInt8, target: UInt8) -> UInt32? {
        bindings?.jvmNumericConversion(source, target)
    }

    static func jvmNarrowingOpcode(kind: UInt8) -> UInt8? {
        bindings?.jvmNarrowingOpcode(kind)
    }

    // ABI tags shared with AnnotationUseSiteTargetFFI.lean.
    enum AnnotationDeclCategory: UInt8 {
        case classLike = 0, function = 1, property = 2, typeAlias = 3, enumEntry = 4
    }

    enum ExplicitAnnotationUsageSite: UInt8 {
        case property = 1, field = 2, delegate = 3, getter = 4, setter = 5, extensionReceiver = 6
    }

    static func explicitAnnotationUsageSite(
        _ target: String,
        on category: AnnotationDeclCategory,
        diagnostics: DiagnosticEngine,
        at range: SourceRange?
    ) -> ExplicitAnnotationUsageSite? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let targetCode: UInt8 = switch target.lowercased() {
        case "property": 1
        case "field": 2
        case "delegate": 3
        case "get": 4
        case "set": 5
        case "receiver": 6
        default: 0
        }
        let siteCode = bindings.explicitAnnotationUsageSite(category.rawValue, targetCode)
        if siteCode == 0 { return nil }
        guard let site = ExplicitAnnotationUsageSite(rawValue: siteCode) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return site
    }

    static func verificationTypeTag(isHandlerSlot: Bool, uninitialized: Int?, isThis: Bool, kind: Int) -> (tag: Int, offset: Int)? {
        guard let bindings else { return nil }
        let input: [UInt64] = [isHandlerSlot ? 1 : 0, uninitialized.map { UInt64(max($0, 0)) } ?? UInt64.max, isThis ? 1 : 0, UInt64(kind)]
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.verificationTypeTag(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 2 else { return nil }
        return (tag: Int(output[0]), offset: Int(output[1]))
    }

    static func adaptedReferenceRouting(_ input: [UInt64], paramCount: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: max(paramCount, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.adaptedReferenceRouting(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func defaultMaskLayout(paramCount: Int, layoutCount: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        let input: [UInt64] = [UInt64(paramCount), UInt64(layoutCount)]
        var output = Array(repeating: UInt64.max, count: max(1 + layoutCount * 2, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.defaultMaskLayout(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func composeMaskPlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)?? {
        guard let bindings else { return nil }
        let input: [UInt64] = [UInt64(paramCount), hasDefault ? 1 : 0, UInt64(maskCount)]
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.composeMaskPlan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if count == 0 { return .some(nil) }
        guard count == 2 else { return nil }
        return .some((changes: Int(output[0]), defaults: Int(output[1])))
    }

    static func propagateConstraintBounds(
        _ records: [UInt64],
        rowCount: Int,
        variableCount: Int,
        context: UnsafeMutableRawPointer,
        isSubtype: ConstraintBoundSubtype,
        emit: ConstraintBoundOutput
    ) -> Bool {
        guard let bindings else { return false }
        return records.withUnsafeBufferPointer { buffer in
            guard let words = buffer.baseAddress else { return false }
            return bindings.propagateConstraintBounds(
                words, buffer.count / 4, rowCount, variableCount, context, isSubtype, emit
            ) == 1
        }
    }

    enum OverloadDecision {
        case noCandidates
        case winner(Int)
        case ambiguous
    }

    static func selectOverload(
        candidateCount: Int,
        context: UnsafeRawPointer,
        query: OverloadQuery
    ) -> OverloadDecision? {
        guard let bindings else { return nil }
        switch bindings.selectOverload(candidateCount, context, query) {
        case 0 where candidateCount == 0:
            return .noCandidates
        case 1 where candidateCount > 1:
            return .ambiguous
        case let result where result >= 2 && result - 2 < UInt64(candidateCount):
            return .winner(Int(result - 2))
        default:
            return nil
        }
    }

    static func overrideDefaultProviderBatch(
        _ input: [UInt64], outputCapacity: Int, version: UInt32 = LeanBatchCall.abiVersion
    ) -> Result<[UInt64], LeanBatchCall.Failure> {
        LeanBatchCall.invoke(bindings?.overrideDefaultProviderBatch, input: input, outputCapacity: outputCapacity, version: version)
    }

    static func overrideDefaultProvider(_ input: [UInt64], rootCount: Int) -> [UInt64]? {
        switch overrideDefaultProviderBatch(input, outputCapacity: rootCount) {
        case let .success(output): return output
        case .failure(.missingEntryPoint): break
        case .failure: return nil
        }
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: max(rootCount, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let source = inputBuffer.baseAddress, let destination = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return bindings.overrideDefaultProvider(source, inputBuffer.count, destination, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func signatureVariancePrefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> Int? {
        guard let bindings else { return nil }
        let input: [UInt64] = [UInt64(kind), UInt64(declVariance), parameterPosition ? 1 : 0, suppressed ? 1 : 0]
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.signatureVariancePrefix(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return Int(output[0])
    }

    static func valueClassCarrier(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Int? {
        guard let bindings else { return nil }
        let input: [UInt64] = [nullable ? 1 : 0, underlyingIsReference ? 1 : 0, underlyingIsNullable ? 1 : 0]
        var output = Array(repeating: UInt64.max, count: 1)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.valueClassCarrier(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return Int(output[0])
    }

    /// nil means the bridge is unavailable. An empty plan is a rejected descriptor.
    static func methodDescriptorEnds(_ bytes: UnsafeBufferPointer<UInt8>) -> [Int]? {
        guard let bindings else { return nil }
        var ends = [Int](repeating: 0, count: bytes.count)
        let count = ends.withUnsafeMutableBufferPointer { buffer in
            bindings.methodDescriptor(bytes.baseAddress, bytes.count, buffer.baseAddress)
        }
        guard (0...bytes.count).contains(count) else { return nil }
        ends.removeLast(ends.count - count)
        return ends
    }

    static func deflateHuffman(_ lengths: [Int], outputCapacity: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = [UInt64](repeating: 0, count: outputCapacity)
        let count = lengths.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { cells in
                bindings.deflateHuffman(input.baseAddress, input.count, cells.baseAddress!, cells.count)
            }
        }
        guard count > 0, count <= output.count else { return nil }
        output.removeLast(output.count - count)
        return output
    }

    static func wasmControlFlowIntervals(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.wasmControlFlowIntervals(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        output.removeLast(output.count - Int(count))
        return output
    }

    static func signatureClassRefs(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: max(outputCapacity, 1))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.signatureClassRefs(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }

    static func decodeKotlinMetadata(_ chunks: [String], limit: Int) throws -> [UInt8]? {
        let unavailable = JVMFrontendError(
            message: "Unable to run the bundled Lean Kotlin metadata decoder. \(runtimeRebuildInstructions)"
        )
        guard let bindings else { throw unavailable }
        let budget = max(limit, 0)
        var units: [UInt16] = []
        for chunk in chunks {
            for unit in chunk.utf16 {
                // The first code unit can be a marker outside the payload budget.
                guard units.count <= budget else { return nil }
                units.append(unit)
            }
        }
        let firstChunkNonempty: UInt8 = chunks.first?.isEmpty == false ? 1 : 0
        var output = Array(repeating: UInt8(0), count: min(units.count, budget))
        let count = units.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { bytes in
                bindings.decodeKotlinMetadata(
                    input.baseAddress, input.count, firstChunkNonempty, budget, bytes.baseAddress, bytes.count
                )
            }
        }
        if count == UInt.max { return nil }
        guard count <= UInt(output.count) else { throw unavailable }
        output.removeLast(output.count - Int(count))
        return output
    }

    static func compareMavenVersions(_ left: [UInt64], _ right: [UInt64]) -> ComparisonResult {
        guard let bindings else { preconditionFailure("Lean Maven version comparison is unavailable") }
        let result = left.withUnsafeBufferPointer { leftBuffer in
            right.withUnsafeBufferPointer { rightBuffer in
                bindings.compareMavenVersions(
                    leftBuffer.baseAddress, leftBuffer.count, rightBuffer.baseAddress, rightBuffer.count
                )
            }
        }
        switch result {
        case 0: return .orderedAscending
        case 1: return .orderedSame
        case 2: return .orderedDescending
        default: preconditionFailure("Lean returned an invalid Maven version comparison")
        }
    }

    static func inlineBudgetOperation(_ input: [UInt64]) -> [UInt64]? {
        guard let bindings else { return nil }
        var output = Array(repeating: UInt64.max, count: 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.inlineBudget(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }


    enum InlineLabelPlan {
        case allocation(mapping: [Int32: Int32], nextLabel: Int32)
        case overflow
    }

    static func inlineLabelPlan(sources: Set<Int32>, first: Int32) -> InlineLabelPlan? {
        guard let bindings else { return nil }
        // Bias source IDs so Lean's Nat ordering matches Swift's Int32 ordering.
        let signBit: UInt32 = 0x8000_0000
        var input = [UInt64(first), UInt64(Int32.max)]
        input.append(contentsOf: sources.lazy.map { UInt64(UInt32(bitPattern: $0) ^ signBit) })
        var output = Array(repeating: UInt64.max, count: 1 + 2 * sources.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.inlineLabels(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if written == 0 { return .overflow }
        guard written == UInt64(output.count),
              let nextLabel = Int32(exactly: output[0]), nextLabel >= first
        else { return nil }
        var mapping = Dictionary<Int32, Int32>(minimumCapacity: sources.count)
        for index in stride(from: 1, to: output.count, by: 2) {
            guard let encodedSource = UInt32(exactly: output[index]),
                  let target = Int32(exactly: output[index + 1]), target >= first, target < nextLabel
            else { return nil }
            let source = Int32(bitPattern: encodedSource ^ signBit)
            guard sources.contains(source), mapping.updateValue(target, forKey: source) == nil else { return nil }
        }
        return .allocation(mapping: mapping, nextLabel: nextLabel)
    }

    static func physicalRepr(isStringStruct: Bool) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.physicalRepr(isStringStruct ? 1 : 0)
    }

    static func physicalFieldIndex(_ field: UInt64) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.physicalFieldIndex(field)
    }

    static func externalPhysicalSignaturePlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let bindings, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.externalPhysicalSignature(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }


    static func nullAssertDecision(flags: UInt64) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.nullAssertDecision(flags)
    }

    static func projectionCompositionTable() -> UInt64? {
        bindings?.projectionCompositionTable(0)
    }

    static func compareOverrideVisibility(_ child: UInt8, _ base: UInt8) -> UInt8? {
        bindings?.compareOverrideVisibility(child, base)
    }

    static func coroutineResumeDecision(flags: UInt64) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.coroutineResumeDecision(flags)
    }


    static func closureCaptureDecision(flags: UInt64) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.closureCaptureDecision(flags)
    }


    static func gcFrameExitPlan(_ input: [UInt64]) -> [UInt64]? {
        guard let bindings, input.count == 3 else { return nil }
        var output = Array(repeating: UInt64.max, count: 7)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                bindings.gcFrameExit(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count > 0, count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }


    static var integerNarrowingPlan: IntegerNarrowingPlan? {
        bindings?.integerNarrowingPlan
    }

    static func valueClassReadPlan(flags: UInt64) -> UInt64? {
        guard let bindings else { return nil }
        return bindings.valueClassReadPlan(flags)
    }


    static func scanUnicodeEscape(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let bindings else { return decodeUnicodeEscapeScanResult(nil) }
        let result = bindings.scanUnicodeEscape(
            input.count, input.first, input.second, input.third, input.fourth, input.fifth
        )
        return decodeUnicodeEscapeScanResult(result)
    }

    static func decodeUnicodeEscapeScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard length == 5 else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }

    static func scanUTF8Scalar(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let bindings else { return decodeUTF8ScalarScanResult(nil) }
        let result = bindings.scanUTF8Scalar(
            input.count, input.first, input.second, input.third, input.fourth, input.fifth
        )
        return decodeUTF8ScalarScanResult(result)
    }

    static func decodeUTF8ScalarScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard (1 ... 4).contains(length) else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }

    private enum LookaheadOperation: UInt8 {
        case emptyLambdaParamTypeArrow = 48
        case angles = 0, parens, annotation, defaultTypeArguments, anonymousFunction, leadingPrefix, annotatedEnumEntry
        case primaryConstructorHeader, propertyTailAccessor, explicitBackingField
        case objectExpression, ambiguousDeclarationPrefix
        case afterBlock, afterNewline, recovery, nestingRecovery, qualifiedPath, headerDeclaration
        case callArgumentPrefix = 41
        case topLevelRecovery = 19, declarationDispatch, declarationPrefixHead
        case labelStart, loopStart, typeNameStart, whenConditionNewline, companionName, bareDeclarationStart
        case constructorTail, declarationHeaderNewline, whenSubjectTail, parenthesizedReceiver, contextClauseTail
        case controlFlowCondition, whereClauseStart, whereClauseBoundEnd
        case pendingInfixOperator, barePropertyAccessor
        case blockRecovery = 49
    }

    struct PendingInfixScan: Equatable {
        let accepted: Bool
        let stopOffset: Int
    }

    private static func decodePendingInfixScan(_ result: UInt, count: Int) -> PendingInfixScan? {
        guard result != 0, result != UInt.max else { return nil }
        let encoded = result - 1
        guard let stopOffset = Int(exactly: encoded >> 1), stopOffset <= count else { return nil }
        return PendingInfixScan(accepted: encoded & 1 != 0, stopOffset: stopOffset)
    }

    private static func pendingInfixScan(
        state: UnsafeMutableRawPointer, reader: ReadToken, count: Int, diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> PendingInfixScan? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let result = bindings.lookahead(
            state, reader, count, 0, LookaheadOperation.pendingInfixOperator.rawValue, 0
        )
        guard let scan = decodePendingInfixScan(result, count: count) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return scan
    }

    struct CallArgumentPrefix: Equatable {
        let labelIndex: Int?
        let isSpread: Bool
        let expressionStart: Int
    }

    static func scanCallArgumentPrefix(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> CallArgumentPrefix? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readCallArgumentToken,
                    buffer.count, 0, LookaheadOperation.callArgumentPrefix.rawValue, 0
                )
            }
        }
        guard (1...16).contains(result) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let packed = result - 1
        let offset = Int(packed >> 2)
        let hasLabel = packed & 1 != 0
        guard offset <= tokens.count, !hasLabel || offset >= 2 else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return CallArgumentPrefix(
            labelIndex: hasLabel ? tokens.startIndex : nil,
            isSpread: packed & 2 != 0,
            expressionStart: tokens.startIndex + offset
        )
    }

    static func pendingInfixScan<C: BidirectionalCollection>(
        _ tokens: C, diagnostics: DiagnosticEngine? = nil
    ) -> PendingInfixScan? where C.Element == Token {
        let range = tokens.last?.rangeIfAvailable
        let scan: (UnsafeBufferPointer<Token>) -> PendingInfixScan? = { buffer in
            withUnsafePointer(to: buffer) { state in
                pendingInfixScan(
                    state: UnsafeMutableRawPointer(mutating: state), reader: readFlatPendingInfixToken,
                    count: buffer.count, diagnostics: diagnostics, range: range
                )
            }
        }
        return tokens.withContiguousStorageIfAvailable(scan) ?? Array(tokens).withUnsafeBufferPointer(scan)
    }

    static func emptyLambdaParamTypeArrowIndex(
        in tokens: [Token], diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readEmptyLambdaParamTypeToken,
                    buffer.count, 0, LookaheadOperation.emptyLambdaParamTypeArrow.rawValue, 0
                )
            }
        }
        guard result != UInt.max else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard result > 0 else { return nil }
        guard let index = Int(exactly: result - 1), tokens.indices.contains(index) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return index
    }

    static func pendingInfixScan(_ parser: KotlinParser, children: [SyntaxChild]) -> PendingInfixScan? {
        guard !children.isEmpty else {
            return PendingInfixScan(accepted: false, stopOffset: 0)
        }
        let recent = Array(children.suffix(64))
        var suffixStart = recent.endIndex
        while suffixStart > recent.startIndex {
            guard case let .token(id) = recent[suffixStart - 1], parser.arena.token(id) != nil else { break }
            suffixStart -= 1
        }
        guard suffixStart < recent.endIndex else {
            return PendingInfixScan(accepted: false, stopOffset: 0)
        }
        let trailing = Array(recent[suffixStart...])
        let tail = SyntaxTail(arena: parser.arena, children: trailing, controlFlow: false)
        let range = tail.children.reversed().lazy.compactMap { child -> SourceRange? in
            guard case let .token(id) = child else { return nil }
            return parser.arena.token(id)?.rangeIfAvailable
        }.first
        return withUnsafePointer(to: tail) { state in
            pendingInfixScan(
                state: UnsafeMutableRawPointer(mutating: state), reader: readSyntaxPendingInfixToken,
                count: tail.children.count, diagnostics: parser.diagnostics, range: range
            )
        }
    }

    private static func lookahead(
        _ parser: KotlinParser, offset: Int, operation: LookaheadOperation,
        argument: UInt = 0, reader: ReadToken = readToken
    ) -> Int? {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.lookahead(
                state, reader, parser.stream.tokens.count, parser.stream.index + offset,
                operation.rawValue, argument
            )
        }
        if result == UInt.max {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return result == 0 ? nil : Int(result - 1)
    }

    enum DeclarationDispatch: Int {
        case classDecl, objectDecl, interfaceDecl, funInterface, function, property, typeAlias
        case enumDecl, packageHeader, importHeader, constructor
        case companionObject, companionBlock, retryAfterCompanion, retryAfterEnum
        case statement, prefixedStatement, invalidAccessor
    }

    static func declarationDispatch(_ parser: KotlinParser, hasPrefix: Bool) -> DeclarationDispatch? {
        guard let code = lookahead(
            parser, offset: 0, operation: .declarationDispatch, argument: hasPrefix ? 1 : 0,
            reader: readDeclarationDispatchToken
        ) else { return nil }
        guard let dispatch = DeclarationDispatch(rawValue: code) else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return dispatch
    }

    static func offsetPastTypeArguments(_ parser: KotlinParser, from offset: Int) -> Int {
        lookahead(parser, offset: offset, operation: .angles, reader: readTokenKind).map { $0 - parser.stream.index } ?? offset
    }

    static func offsetPastParens(_ parser: KotlinParser, from offset: Int, maxDistance: Int?) -> Int {
        let limit = maxDistance.map { UInt(clamping: $0) + 1 } ?? 0
        return lookahead(parser, offset: offset, operation: .parens, argument: limit)
            .map { $0 - parser.stream.index } ?? offset
    }

    static func offsetAfterParenthesizedReceiver(_ parser: KotlinParser, from offset: Int, maxDistance: Int?) -> Int? {
        let limit = maxDistance.map { UInt(clamping: $0) + 1 } ?? 0
        return lookahead(parser, offset: offset, operation: .parenthesizedReceiver, argument: limit, reader: readTokenKind)
            .map { $0 - parser.stream.index }
    }

    static func offsetPastAnnotation(_ parser: KotlinParser, from offset: Int) -> Int? {
        lookahead(parser, offset: offset, operation: .annotation).map { $0 - parser.stream.index }
    }

    static func findWhereKeywordIndex(in tokens: [Token], diagnostics: DiagnosticEngine?) -> Int? {
        tokenArrayLookahead(tokens, from: 0, operation: .whereClauseStart, diagnostics: diagnostics)
    }

    static func whereClauseBoundEnd(
        in tokens: [Token], from offset: Int, diagnostics: DiagnosticEngine?
    ) -> Int? {
        tokenArrayLookahead(tokens, from: offset, operation: .whereClauseBoundEnd, diagnostics: diagnostics)
    }

    private static func tokenArrayLookahead(
        _ tokens: [Token], from start: Int, operation: LookaheadOperation, diagnostics: DiagnosticEngine?
    ) -> Int? {
        let failureRange = tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : tokens.last?.rangeIfAvailable
        guard start >= 0, start <= tokens.count, let bindings else {
            reportUnavailable(diagnostics, at: failureRange)
            return nil
        }
        let run: (UnsafeBufferPointer<Token>) -> Int? = { buffer in
            withUnsafePointer(to: buffer) { pointer in
                let state = UnsafeMutableRawPointer(mutating: pointer)
                let encoded = bindings.lookahead(
                    state, readWhereClauseToken, tokens.count, start, operation.rawValue, 0
                )
                guard encoded != UInt.max else {
                    reportUnavailable(diagnostics, at: failureRange)
                    return nil
                }
                guard encoded > 0, let index = Int(exactly: encoded - 1), index <= tokens.count else {
                    return nil
                }
                return index
            }
        }
        return tokens.withUnsafeBufferPointer(run)
    }

    enum LeadingPrefixMode: UInt {
        case declaration, annotations, receiver
    }

    static func scanLeadingPrefix(
        _ parser: KotlinParser, mode: LeadingPrefixMode
    ) -> (consumed: Int, recovered: Bool)? {
        let reader = mode == .receiver ? readReceiverToken : readToken
        guard let packed = lookahead(
            parser, offset: 0, operation: .leadingPrefix, argument: mode.rawValue, reader: reader
        ),
              let result = decodeScan(UInt64(packed), parser: parser)
        else { return nil }
        return (result.consumed, packed & 3 == 2)
    }

    enum DeclarationContextClause: Int {
        case absent, group, missingOpen
    }

    enum DeclarationPrefixHead {
        case contextFirst(DeclarationContextClause)
        case prefixFirst(consumed: Int, recovered: Bool, context: DeclarationContextClause)
    }

    static func declarationPrefixHead(_ parser: KotlinParser) -> DeclarationPrefixHead? {
        guard let packed = lookahead(parser, offset: 0, operation: .declarationPrefixHead) else { return nil }
        let consumed = packed >> 5
        guard let clause = DeclarationContextClause(rawValue: (packed >> 2) & 3),
              consumed <= parser.stream.tokens.count - parser.stream.index
        else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        if packed & 16 != 0 { return .contextFirst(clause) }
        return .prefixFirst(consumed: consumed, recovered: packed & 3 == 2, context: clause)
    }

    static func isLabelStart(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .labelStart, reader: readLabelToken) == 1
    }

    static func isLoopStart(_ parser: KotlinParser, kind: TokenKind) -> Bool {
        lookahead(parser, offset: 0, operation: .loopStart, argument: UInt(syntaxPolicyTokenCode(kind).rawValue)) == 1
    }

    static func canStartTypeName(_ parser: KotlinParser, after kind: TokenKind?) -> Bool {
        let code = kind.map(syntaxPolicyTokenCode) ?? .other
        return lookahead(parser, offset: 0, operation: .typeNameStart, argument: UInt(code.rawValue)) == 1
    }

    static func whenConditionContinuesAfterLineBreak(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .whenConditionNewline) == 1
    }

    static func isCompanionObjectName(_ parser: KotlinParser, kind: TokenKind) -> Bool {
        var code = syntaxPolicyTokenCode(kind).rawValue
        if case .softKeyword = kind { code |= 8192 }
        return lookahead(parser, offset: 0, operation: .companionName, argument: UInt(code)) == 1
    }

    static func isBareDeclarationStart(_ parser: KotlinParser, kind: TokenKind) -> Bool {
        lookahead(
            parser, offset: 0, operation: .bareDeclarationStart, argument: UInt(syntaxPolicyTokenCode(kind).rawValue)
        ) == 1
    }

    static func constructorTailCount(_ parser: KotlinParser) -> Int {
        let start = parser.stream.index
        guard let end = lookahead(parser, offset: 0, operation: .constructorTail, reader: readSyntaxPolicyToken)
        else { return 0 }
        guard end >= start, end <= parser.stream.tokens.count else {
            parser.reportUnavailableLeanParser()
            return 0
        }
        return end - start
    }

    static func stopsDeclarationHeaderAtNewline(
        _ parser: KotlinParser, includeBlock: Bool, allowsClassHeaderColon: Bool, allowsClassDelegation: Bool
    ) -> Bool {
        let options: UInt = (includeBlock ? 1 : 0) | (allowsClassHeaderColon ? 2 : 0) | (allowsClassDelegation ? 4 : 0)
        return lookahead(
            parser, offset: 0, operation: .declarationHeaderNewline, argument: options, reader: readSyntaxPolicyToken
        ) == 1
    }

    static func consumedTokensEndWithWhenSubject(_ parser: KotlinParser, children: [SyntaxChild]) -> Bool {
        !children.isEmpty && syntaxTailMatches(parser, children: children, operation: .whenSubjectTail)
    }

    static func consumedTokensEndWithContextClause(_ parser: KotlinParser, children: [SyntaxChild]) -> Bool {
        !children.isEmpty && syntaxTailMatches(parser, children: children, operation: .contextClauseTail)
    }

    static func endsWithControlFlowCondition(_ parser: KotlinParser, children: [SyntaxChild]) -> Bool {
        !children.isEmpty && syntaxTailMatches(parser, children: children, operation: .controlFlowCondition)
    }

    static func endsWithControlFlowCondition<C: BidirectionalCollection>(
        _ tokens: C, diagnostics: DiagnosticEngine?
    ) -> Bool where C.Element == Token {
        guard let last = tokens.last else { return false }
        guard let bindings else {
            reportUnavailable(diagnostics, at: last.range)
            return false
        }
        let classify: (UnsafeBufferPointer<Token>) -> Bool = { buffer in
            let result = withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readFlatControlFlowTailToken,
                    buffer.count, 0, LookaheadOperation.controlFlowCondition.rawValue, 0
                )
            }
            if result == UInt.max { reportUnavailable(diagnostics, at: last.range) }
            return result == 2
        }
        return tokens.withContiguousStorageIfAvailable(classify) ?? Array(tokens).withUnsafeBufferPointer(classify)
    }

    private static func syntaxTailMatches(
        _ parser: KotlinParser, children: [SyntaxChild], operation: LookaheadOperation,
        reader: ReadToken = readSyntaxTailToken
    ) -> Bool {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return false
        }
        let controlFlow = operation == .controlFlowCondition
        let tail = SyntaxTail(arena: parser.arena, children: children, controlFlow: controlFlow)
        let result = withUnsafePointer(to: tail) { state in
            bindings.lookahead(
                UnsafeMutableRawPointer(mutating: state), reader,
                children.count, 0, operation.rawValue, controlFlow ? 1 : 0
            )
        }
        if result == UInt.max { parser.reportUnavailableLeanParser() }
        return result == 2
    }

    static func valueParameterDefaultStartsTypeArguments(_ parser: KotlinParser) -> Bool {
        let anchored = parser.lastConsumedToken.map { parser.isIdentifierLike($0.kind) } ?? false
        return lookahead(parser, offset: 0, operation: .defaultTypeArguments, argument: anchored ? 1 : 0) == 1
    }

    static func isAnonymousFunctionExpressionStart(_ parser: KotlinParser, at offset: Int) -> Bool {
        lookahead(parser, offset: offset, operation: .anonymousFunction) == 1
    }

    static func enumEntryStartsAfterLeadingAnnotations(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .annotatedEnumEntry) == 1
    }

    static func startsPrimaryConstructorHeader(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .primaryConstructorHeader) == 1
    }

    static func isExplicitBackingFieldStart(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .explicitBackingField) == 1
    }

    static func isObjectExpressionStart(_ parser: KotlinParser) -> Bool {
        lookahead(parser, offset: 0, operation: .objectExpression) == 1
    }

    static func isAmbiguousDeclarationPrefix(_ parser: KotlinParser, kind: TokenKind) -> Bool {
        lookahead(
            parser, offset: 0, operation: .ambiguousDeclarationPrefix,
            argument: UInt(tokenCode(kind).rawValue)
        ) == 1
    }

    static func continuesAfterBlock(_ parser: KotlinParser, sawTry: Bool) -> Bool {
        lookahead(parser, offset: 0, operation: .afterBlock, argument: sawTry ? 1 : 0) == 1
    }

    static func continuesExpressionAfterNewline(_ parser: KotlinParser, kind: TokenKind) -> Bool {
        lookahead(
            parser, offset: 0, operation: .afterNewline,
            argument: UInt(tokenCode(kind).rawValue)
        ) == 1
    }

    static func continuesExpressionBeforeNewline(_ token: Token, diagnostics: DiagnosticEngine? = nil) -> Bool {
        classifyToken(token, diagnostics: diagnostics, using: bindings?.classifyBeforeNewline) ?? false
    }

    static func shouldSplitStatementOnNewline(_ token: Token, diagnostics: DiagnosticEngine? = nil) -> Bool {
        classifyToken(token, diagnostics: diagnostics, using: bindings?.classifySplitOnNewline) ?? true
    }

    static func shouldStopStatementBefore(
        _ token: Token, inBlock: Bool, hasLeadingNewline: Bool, diagnostics: DiagnosticEngine
    ) -> Bool {
        let kind = statementBoundaryTokenCode(token.kind)
        guard let result = bindings?.classifyStatementStop(
            UInt8(kind.rawValue), inBlock ? 1 : 0, hasLeadingNewline ? 1 : 0
        ), result >= 0 else {
            reportUnavailable(diagnostics, at: token.rangeIfAvailable)
            return token.kind == .eof || token.kind == .symbol(.rBrace)
        }
        return result == 1
    }

    enum ControlFlowBodyDispatch: Int32 {
        case inlineBody = 0, block, ifStatement, whenStatement, tryStatement, loop
    }

    static func controlFlowBodyDispatch(_ token: Token, diagnostics: DiagnosticEngine) -> ControlFlowBodyDispatch {
        let kind = token.kind == .keyword(.try) ? TokenCode.tryKeyword : controlFlowTokenCode(token.kind)
        guard let result = bindings?.dispatchControlFlowBody(UInt8(kind.rawValue)),
              let dispatch = ControlFlowBodyDispatch(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: token.rangeIfAvailable)
            return .inlineBody
        }
        return dispatch
    }

    static func recoverySkipCount(
        _ parser: KotlinParser, inBlock: Bool, fromNestingLimit: Bool = false
    ) -> Int? {
        statementBoundaryScanCount(
            parser, operation: fromNestingLimit ? .nestingRecovery : .recovery, argument: inBlock ? 1 : 0
        )
    }

    struct StatementRecovery {
        let skippedCount: Int
        let forceAdvance: Bool
    }

    static func blockRecovery(_ parser: KotlinParser) -> StatementRecovery? {
        guard let encoded = lookahead(parser, offset: 0, operation: .blockRecovery, reader: readStatementBoundaryToken)
        else { return nil }
        let plan = StatementRecovery(skippedCount: encoded >> 1, forceAdvance: encoded & 1 != 0)
        guard plan.skippedCount + (plan.forceAdvance ? 1 : 0) <= parser.stream.tokens.count - parser.stream.index else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return plan
    }

    static func topLevelRecovery(_ parser: KotlinParser, before: Int) -> StatementRecovery? {
        if let result = lookahead(
            parser, offset: 0, operation: .topLevelRecovery, argument: UInt(before), reader: readStatementBoundaryToken
        ) {
            guard result != 0 else { return nil }
            let encoded = result - 1
            let plan = StatementRecovery(skippedCount: encoded >> 1, forceAdvance: encoded & 1 != 0)
            let count = plan.skippedCount + (plan.forceAdvance ? 1 : 0)
            if count <= parser.stream.tokens.count - parser.stream.index { return plan }
            parser.reportUnavailableLeanParser()
        }
        guard parser.stream.index == before else { return nil }
        return StatementRecovery(skippedCount: 0, forceAdvance: !parser.stream.atEOF())
    }

    static func qualifiedPathCount(_ parser: KotlinParser, allowImportWildcard: Bool, stopAtAs: Bool) -> Int {
        let options: UInt = (allowImportWildcard ? 1 : 0) | (stopAtAs ? 2 : 0)
        return statementBoundaryScanCount(parser, operation: .qualifiedPath, argument: options) ?? 0
    }

    enum HeaderAlias: Int {
        case absent = 0, missing = 1, present = 2
    }

    struct HeaderPlan {
        let hasKeyword: Bool
        let pathCount: Int
        let alias: HeaderAlias
        let hasTerminator: Bool
    }

    static func headerPlan(_ parser: KotlinParser, isImport: Bool) -> HeaderPlan? {
        guard let result = lookahead(
            parser, offset: 0, operation: .headerDeclaration, argument: isImport ? 1 : 0,
            reader: readStatementBoundaryToken
        ) else { return nil }
        guard let alias = HeaderAlias(rawValue: (result >> 2) & 3) else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        let plan = HeaderPlan(
            hasKeyword: result & 1 != 0,
            pathCount: result >> 4,
            alias: alias,
            hasTerminator: result & 2 != 0
        )
        let count = (plan.hasKeyword ? 1 : 0) + plan.pathCount + alias.rawValue + (plan.hasTerminator ? 1 : 0)
        guard count <= parser.stream.tokens.count - parser.stream.index else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return plan
    }

    static func parseFile(_ parser: KotlinParser, assembly: KotlinParser.FileAssembly) -> FilePlacementAction {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return FilePlacementAction(flags: 0)
        }
        let result = withExtendedLifetime((parser, assembly)) {
            bindings.parseFile(
                Unmanaged.passUnretained(parser).toOpaque(), Unmanaged.passUnretained(assembly).toOpaque(),
                readFileTopLevelToken, recordGenuineCache, reportBudget, parseFileItem, emitFileItem,
                parser.stream.tokens.count, parser.stream.index, UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        if result > 255 { parser.reportUnavailableLeanParser() }
        return FilePlacementAction(flags: result <= 511 ? UInt8(truncatingIfNeeded: result) : 0)
    }

    private static func syntaxKindCode(_ kind: SyntaxKind) -> UInt8 {
        switch kind {
        case .kotlinFile: 0
        case .script: 1
        case .packageHeader: 2
        case .importList: 3
        case .importHeader: 4
        case .classDecl: 5
        case .objectDecl: 6
        case .interfaceDecl: 7
        case .funDecl: 8
        case .propertyDecl: 9
        case .propertyAccessor: 10
        case .typeAliasDecl: 11
        case .enumEntry: 12
        case .constructorDecl: 13
        case .statement: 14
        case .block: 15
        case .loopStmt: 16
        case .tryExpr: 17
        case .ifExpr: 18
        case .whenExpr: 19
        case .whenEntry: 20
        case .whenConditionList: 21
        case .whenCondition: 22
        case .callExpr: 23
        case .typeArgs: 24
        }
    }

    struct FilePlacementAction {
        fileprivate let flags: UInt8
        var lateImport: Bool { flags & 16 != 0 }
        var appendImport: Bool { flags & 32 != 0 }
        var flushImports: Bool { flags & 64 != 0 }
        var rootKind: SyntaxKind { flags & 128 != 0 ? .script : .kotlinFile }
    }

    private static func statementBoundaryScanCount(
        _ parser: KotlinParser, operation: LookaheadOperation, argument: UInt
    ) -> Int? {
        guard let end = lookahead(
            parser, offset: 0, operation: operation, argument: argument, reader: readStatementBoundaryToken
        ) else { return nil }
        let start = parser.stream.index
        guard end >= start, end <= parser.stream.tokens.count else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return end - start
    }

    private static func classifyToken(
        _ token: Token, diagnostics: DiagnosticEngine?, using classify: ClassifyToken?
    ) -> Bool? {
        guard let result = classify?(UInt8(tokenCode(token.kind).rawValue)), result >= 0 else {
            reportUnavailable(diagnostics, at: token.rangeIfAvailable)
            return nil
        }
        return result == 1
    }

    private static let runtimeRebuildInstructions = "Build it with Scripts/build_lean.sh and rebuild the compiler."

    static func reportUnavailable(_ diagnostics: DiagnosticEngine?, at range: SourceRange?) {
        diagnostics?.error(
            "KSWIFTK-PARSE-0032",
            "Unable to run the bundled Lean parser. \(runtimeRebuildInstructions)",
            range: range
        )
    }

    static func scanLocalDestructuring(
        _ tokens: [Token], startIndex: Int, interner: StringInterner, diagnostics: DiagnosticEngine?
    ) -> LocalDestructuringPlan? {
        let afterKeyword = startIndex + 1
        guard tokens.indices.contains(afterKeyword) else { return nil }
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens[afterKeyword].rangeIfAvailable)
            return nil
        }
        var state = LocalDestructuringState(tokens: tokens, interner: interner)
        let status = withUnsafeMutablePointer(to: &state) { pointer in
            bindings.localDestructuring(
                UnsafeMutableRawPointer(pointer), readLocalDestructuringToken, writeLocalDestructuringRow,
                tokens.count, afterKeyword, startIndex == -1 ? 1 : 0
            )
        }
        if status == UInt64.max {
            reportUnavailable(diagnostics, at: tokens[afterKeyword].rangeIfAvailable)
        }
        return status == 1 ? state.plan : nil
    }

    static func scanBalancedGroup(
        _ parser: KotlinParser, opening: Symbol, closing: Symbol,
        allowsValueParameters: Bool, allowsWhenSubjectVariable: Bool
    ) -> (consumed: Int, unterminated: Bool)? {
        guard let bindings else { return nil }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let options: UInt8 = (allowsValueParameters ? 1 : 0) | (allowsWhenSubjectVariable ? 2 : 0)
        let result = withExtendedLifetime(parser) {
            bindings.scanGroup(
                state, readToken, recordCache, reportBudget,
                parser.stream.tokens.count, parser.stream.index,
                UInt8(tokenCode(.symbol(opening)).rawValue),
                UInt8(tokenCode(.symbol(closing)).rawValue), options,
                UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        return decodeScan(result, parser: parser)
    }

    static func lambdaParameterRanges(
        in tokens: [Token], preservingEmptyRanges: Bool, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>]? {
        guard !tokens.isEmpty else { return [] }
        guard let bindings else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        var ranges: [Range<Int>] = []
        let count = tokens.withUnsafeBufferPointer { buffer -> UInt64 in
            let scan = LambdaParameterScanState(tokens: buffer)
            let result = withExtendedLifetime(scan) {
                bindings.lambdaParameterRanges(
                    Unmanaged.passUnretained(scan).toOpaque(),
                    readLambdaParameterToken,
                    emitLambdaParameterRange,
                    buffer.count,
                    preservingEmptyRanges ? 1 : 0
                )
            }
            guard let reportedCount = Int(exactly: result), reportedCount == scan.ranges.count else {
                return UInt64.max
            }
            ranges = scan.ranges
            return result
        }
        guard Int(exactly: count) == ranges.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return ranges
    }

    static func canStartTypeArguments(_ parser: KotlinParser, hasAnchorToken: Bool) -> Bool? {
        guard let bindings else { return nil }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.canStart(
                state, readTokenKind, parser.stream.tokens.count, parser.stream.index, hasAnchorToken ? 1 : 0
            )
        }
        guard result >= 0 else { return nil }
        return result == 1
    }

    static func scanTypeArguments(_ parser: KotlinParser) -> (consumed: Int, unterminated: Bool)? {
        guard let bindings else { return nil }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.scan(
                state,
                readTypeArgumentToken,
                recordTypeArgumentCache,
                reportBudget,
                parser.stream.tokens.count,
                parser.stream.index,
                UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        return decodeScan(result, parser: parser)
    }

    static func nextFunctionParameterBoundary(
        in tokens: [Token], from start: Int, to end: Int
    ) -> (separator: Int, typeStart: Int, hasComma: Bool)? {
        guard let bindings, start >= 0, start <= end, end <= tokens.count,
              end < Int(UInt32.max)
        else {
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.functionParameterBoundary(
                    UnsafeMutableRawPointer(mutating: state), readFunctionParameterToken,
                    buffer.count, start, end
                )
            }
        }
        guard result != UInt64.max,
              let separator = Int(exactly: UInt32(truncatingIfNeeded: result >> 32)),
              let typeStart = Int(exactly: UInt32(truncatingIfNeeded: result)),
              start <= separator, separator <= end, start <= typeStart, typeStart <= separator
        else {
            return nil
        }
        return (separator, typeStart, separator < end)
    }

    static func firstDefaultValueSeparator(in tokens: [Token]) -> Int? {
        guard let bindings, tokens.count < Int(UInt32.max) else {
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.defaultValueSeparator(
                    UnsafeMutableRawPointer(mutating: state), readFunctionParameterToken, buffer.count
                )
            }
        }
        guard result != UInt64.max,
              let separator = Int(exactly: result),
              tokens.indices.contains(separator)
        else {
            return nil
        }
        return separator
    }

    enum StringScanStop: UInt64, Equatable, Sendable {
        case closingQuote
        case endOfInput
        case unterminatedInterpolation
        case fuelExhausted
    }

    enum StringInterpolationKind: Equatable, Sendable {
        case none
        case simpleName
        case expression
        case mixed
    }

    struct StringLiteralScan: Equatable, Sendable {
        let endIndex: Int
        let stop: StringScanStop
        let hasSimpleNameInterpolation: Bool
        let hasExpressionInterpolation: Bool

        var interpolationKind: StringInterpolationKind {
            switch (hasSimpleNameInterpolation, hasExpressionInterpolation) {
            case (false, false): .none
            case (true, false): .simpleName
            case (false, true): .expression
            case (true, true): .mixed
            }
        }
    }

    static func scanStringLiteral(
        in tokens: ArraySlice<Token>, from start: Int, opening: TokenKind
    ) -> StringLiteralScan? {
        guard let bindings,
              start >= tokens.startIndex,
              start <= tokens.endIndex,
              let relativeStart = Int(exactly: start - tokens.startIndex),
              let delimiter = StringTokenCode.encode(opening),
              delimiter != StringTokenCode.other
        else {
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.scanStringLiteral(
                    UnsafeMutableRawPointer(mutating: state),
                    readStringToken,
                    buffer.count,
                    relativeStart,
                    delimiter
                )
            }
        }
        guard result != UInt64.max,
              let stop = StringScanStop(rawValue: result & 3),
              stop != .fuelExhausted,
              let relativeEnd = Int(exactly: result >> 4),
              relativeStart <= relativeEnd,
              relativeEnd <= tokens.count
        else {
            return nil
        }
        return StringLiteralScan(
            endIndex: tokens.startIndex + relativeEnd,
            stop: stop,
            hasSimpleNameInterpolation: result & 4 != 0,
            hasExpressionInterpolation: result & 8 != 0
        )
    }

    enum EnumBodyAction: Int {
        case enumEntry = 0
        case declaration = 1
        case statement = 2
        case separator = 3
        case close = 4
        case eof = 5
    }

    struct EnumBodyDispatch: Equatable {
        let action: EnumBodyAction
        let entryListEnded: Bool
    }

    private enum DeclarationScanMode: UInt8 {
        case verdict = 0
        case boundary = 1
        case enumBody = 3
        case enumBodyListOpen = 4
        case enumBodyListEnded = 5
    }

    enum BlockDispatch: UInt64 {
        case eof, close, statement, constructor, declaration, recover
    }

    static func blockDispatch(_ parser: KotlinParser, isClassBody: Bool, atBlockStart: Bool) -> BlockDispatch? {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        var flags: UInt8 = (isClassBody ? 1 : 0) | (atBlockStart ? 2 : 0)
        if let previous = parser.lastConsumedToken.map({ tokenCode($0.kind) }),
           previous == .semicolon || previous == .closeBrace
        {
            flags |= UInt8(previous.rawValue) << 2
        }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.blockDispatch(
                state, readToken, recordGenuineCache, reportBudget, parser.stream.tokens.count,
                parser.stream.index, flags, UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        guard let dispatch = BlockDispatch(rawValue: result) else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return dispatch
    }

    private static func scanDeclaration(
        _ parser: KotlinParser, at offset: Int, mode: DeclarationScanMode
    ) -> UInt64? {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return nil
        }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.declarationPrefix(
                state, readToken,
                recordGenuineCache, reportBudget, parser.stream.tokens.count,
                parser.stream.index + offset, mode.rawValue, UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        if result == UInt64.max {
            parser.reportUnavailableLeanParser()
            return nil
        }
        return result
    }

    static func declarationPrefixVerdict(_ parser: KotlinParser, at offset: Int) -> KotlinParser.DeclarationPrefixVerdict {
        guard let result = scanDeclaration(parser, at: offset, mode: .verdict) else { return .notDeclaration }
        switch result {
        case 0: return .notDeclaration
        case 1: return .declaration
        case 2: return .overBudget
        default:
            parser.reportUnavailableLeanParser()
            return .notDeclaration
        }
    }

    static func isGenuineDeclarationBoundary(_ parser: KotlinParser) -> Bool {
        guard let result = scanDeclaration(parser, at: 0, mode: .boundary) else { return true }
        return result == 1
    }

    static func enumBodyStartsDeclaration(_ parser: KotlinParser) -> Bool {
        scanDeclaration(parser, at: 0, mode: .enumBody) == 1
    }

    static func enumBodyDispatch(_ parser: KotlinParser, entryListEnded: Bool) -> EnumBodyDispatch {
        let mode: DeclarationScanMode = entryListEnded ? .enumBodyListEnded : .enumBodyListOpen
        guard let result = scanDeclaration(parser, at: 0, mode: mode) else {
            return fallbackEnumBodyDispatch(parser, entryListEnded: entryListEnded)
        }
        guard result <= 11, let action = EnumBodyAction(rawValue: Int(result >> 1)) else {
            parser.reportUnavailableLeanParser()
            return fallbackEnumBodyDispatch(parser, entryListEnded: entryListEnded)
        }
        return EnumBodyDispatch(action: action, entryListEnded: result & 1 != 0)
    }

    private static func fallbackEnumBodyDispatch(
        _ parser: KotlinParser, entryListEnded: Bool
    ) -> EnumBodyDispatch {
        let token = parser.stream.peek()
        if parser.stream.atEOF() {
            return EnumBodyDispatch(action: .eof, entryListEnded: entryListEnded)
        }
        if case .symbol(.rBrace) = token.kind {
            return EnumBodyDispatch(action: .close, entryListEnded: entryListEnded)
        }
        if !entryListEnded,
           parser.isIdentifierLike(token.kind) || enumEntryStartsAfterLeadingAnnotations(parser)
        {
            return EnumBodyDispatch(action: .enumEntry, entryListEnded: entryListEnded)
        }
        if token.kind == .symbol(.comma) || token.kind == .symbol(.semicolon) {
            let ended = entryListEnded || token.kind == .symbol(.semicolon)
            return EnumBodyDispatch(action: .separator, entryListEnded: ended)
        }
        return EnumBodyDispatch(action: .statement, entryListEnded: entryListEnded)
    }

    enum TopLevelDispatch: UInt64 {
        case packageHeader = 0, importHeader = 1, declaration = 2, statement = 3, eof = 4
    }

    static func isPropertyAccessorStart(_ parser: KotlinParser, allowsBodyless: Bool) -> Bool {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return false
        }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.propertyAccessor(
                state, readToken, recordGenuineCache, reportBudget, parser.stream.tokens.count,
                parser.stream.index, allowsBodyless ? 1 : 0, UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        if result == UInt64.max { parser.reportUnavailableLeanParser() }
        return result == 1
    }

    static func propertyTailContainsAccessorHeader(_ parser: KotlinParser, children: [SyntaxChild]) -> Bool {
        let tokens: [UInt32] = children.compactMap { child in
            guard case let .token(id) = child, let token = parser.arena.token(id) else { return nil }
            return encodePropertyTailToken(token.kind)
        }
        guard !tokens.isEmpty else { return false }
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return false
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readPropertyTailToken,
                    buffer.count, 0, LookaheadOperation.propertyTailAccessor.rawValue, 0
                )
            }
        }
        if result == UInt.max { parser.reportUnavailableLeanParser() }
        return result == 2
    }

    static func isBarePropertyAccessor(_ parser: KotlinParser, children: [SyntaxChild]) -> Bool {
        syntaxTailMatches(parser, children: children, operation: .barePropertyAccessor, reader: readBareAccessorChild)
    }

    enum AnnotationPrefixEnd: Equatable {
        case complete(Int)
        case incomplete(Int)
        case overBudget(Int)
    }

    static func annotationPrefixEnd(_ parser: KotlinParser, from offset: Int) -> AnnotationPrefixEnd {
        guard let bindings else {
            parser.reportUnavailableLeanParser()
            return .incomplete(offset)
        }
        let state = Unmanaged.passUnretained(parser).toOpaque()
        let result = withExtendedLifetime(parser) {
            bindings.annotationPrefix(
                state, readToken, reportBudget, parser.stream.tokens.count,
                parser.stream.index + offset, UInt32(KotlinParser.declarationLookaheadWorkLimit)
            )
        }
        let end = Int(result >> 2) - parser.stream.index
        switch result & 3 {
        case 0: return .complete(end)
        case 1: return .incomplete(end)
        case 2: return .overBudget(end)
        default:
            parser.reportUnavailableLeanParser()
            return .incomplete(offset)
        }
    }

    private static func decodeScan(_ result: UInt64, parser: KotlinParser) -> (consumed: Int, unterminated: Bool)? {
        guard let consumed = Int(exactly: result >> 2),
              consumed <= parser.stream.tokens.count - parser.stream.index
        else { return nil }
        return (consumed, result & 3 >= 2)
    }

    private enum TokenCode: UInt32 {
        case other = 0, openAngle, closeAngle, at, dot, colon
        case openParen, closeParen, openBracket, closeBracket, openBrace, closeBrace
        case templateStart, templateEnd, context, modifier, declaration, varianceIn, eof
        case identifier, star, varianceOut, comma, question, questionDot, doubleColon
        case assign, funKeyword, objectKeyword, semicolon
        case bang, bangBang, isKeyword, literal, expressionKeyword, plus, minus, stringStart
        case catchKeyword, finallyKeyword, elseKeyword, asKeyword, byKeyword
        case slash, percent, ampAmp, barBar, equalEqual, bangEqual
        case tripleEqual, notTripleEqual, lessOrEqual, greaterOrEqual
        case plusAssign, minusAssign, starAssign, slashAssign, percentAssign
        case dotDot, dotDotLt, questionQuestion, questionColon, arrow
        case enumKeyword, importKeyword, returnKeyword, companionKeyword, packageKeyword
        case classKeyword, interfaceKeyword, propertyKeyword, typeAliasKeyword, constructorKeyword, accessorKeyword
        case loopKeyword, whenKeyword, softWhenKeyword, companionNameKeyword, whereKeyword
        case constructorDelegationKeyword, nonToken
        case ifKeyword, forKeyword, whileKeyword, doKeyword
        case tryKeyword = 90
    }

    private enum StringTokenCode {
        static let other: UInt64 = 0
        static let regularQuote: UInt64 = UInt64(1) << 60
        static let rawQuote: UInt64 = UInt64(2) << 60
        static let multiDollarQuoteTag: UInt64 = UInt64(3) << 60
        static let multiDollarRawQuoteTag: UInt64 = UInt64(4) << 60
        static let templateExpressionStart: UInt64 = UInt64(5) << 60
        static let templateExpressionEnd: UInt64 = UInt64(6) << 60
        static let templateSimpleNameStart: UInt64 = UInt64(7) << 60
        static let eof: UInt64 = UInt64(8) << 60
        private static let payloadMask: UInt64 = 0x0FFFFFFFFFFFFFFF

        static func encode(_ kind: TokenKind) -> UInt64? {
            switch kind {
            case .stringQuote: return regularQuote
            case .rawStringQuote: return rawQuote
            case let .multiDollarStringQuote(dollarCount):
                guard let count = UInt64(exactly: dollarCount), count & ~payloadMask == 0 else { return nil }
                return multiDollarQuoteTag | count
            case let .multiDollarRawStringQuote(dollarCount):
                guard let count = UInt64(exactly: dollarCount), count & ~payloadMask == 0 else { return nil }
                return multiDollarRawQuoteTag | count
            case .templateExprStart: return templateExpressionStart
            case .templateExprEnd: return templateExpressionEnd
            case .templateSimpleNameStart: return templateSimpleNameStart
            case .eof: return eof
            default: return other
            }
        }
    }

    private static func accessorKeywordFlags(_ kind: TokenKind) -> UInt32 {
        switch kind {
        case .softKeyword(.get): 33554432
        case .softKeyword(.set): 67108864
        default: 0
        }
    }

    private static func encodePropertyTailToken(_ kind: TokenKind) -> UInt32 {
        switch kind {
        case .keyword, .softKeyword:
            return tokenCode(kind).rawValue | accessorKeywordFlags(kind) | 536870912
        case .eof:
            // An arena token within the buffer must not act as the end-of-buffer sentinel.
            return TokenCode.other.rawValue
        default:
            return tokenCode(kind).rawValue
        }
    }

    private static func encodeToken(
        _ parser: KotlinParser, index: Int, includesReceiverTarget: Bool = false, forTypeArgumentRecovery: Bool = false
    ) -> UInt32 {
        let token = parser.stream.peek(index - parser.stream.index)
        var result = tokenCode(token.kind).rawValue
        if parser.hasLeadingNewline(token) { result |= 256 }
        if parser.isIdentifierLike(token.kind) { result |= 512 }
        if parser.isAnnotationUseSiteTarget(token) { result |= 1024 }
        if token.kind == .keyword(.constructor) || token.kind == .softKeyword(.constructor) {
            result |= 16777216
        }
        if includesReceiverTarget, parser.isReceiverUseSiteTarget(token) { result |= 8388608 }
        let modifierCache = forTypeArgumentRecovery ? parser.typeArgumentModifierLookahead : parser.modifierDeclarationLookahead
        if let cached = modifierCache[index] {
            result |= 2048
            if cached { result |= 4096 }
        }
        if let cached = parser.genuineDeclarationLookahead[index] {
            result |= 2097152
            if cached { result |= 4194304 }
        }
        switch token.kind {
        case .softKeyword(.field):
            result |= 8192 | 1073741824
        case .softKeyword:
            result |= 8192 | accessorKeywordFlags(token.kind)
        case .keyword(.public), .keyword(.private), .keyword(.internal), .keyword(.protected):
            result |= 16384 | 134217728
        case .keyword(.inline):
            result |= 268435456
        case .keyword(.override), .keyword(.final), .keyword(.open), .keyword(.actual), .keyword(.expect),
             .keyword(.vararg), .keyword(.noinline), .keyword(.crossinline):
            result |= 16384
        case .keyword(.val):
            result |= 32768 | 65536 | 1048576
        case .keyword(.var):
            result |= 32768 | 1048576
        case .keyword(.class):
            result |= 131072
        case .keyword(.companion):
            result |= 262144
        case .keyword(.value):
            result |= 524288
        case .keyword(.interface), .keyword(.typealias):
            result |= 1048576
        default:
            break
        }
        return result
    }

    private static func statementBoundaryTokenCode(_ kind: TokenKind) -> TokenCode {
        switch kind {
        case .keyword(.enum): .enumKeyword
        case .keyword(.import): .importKeyword
        case .keyword(.package): .packageKeyword
        case .keyword(.return): .returnKeyword
        case .keyword(.companion): .companionKeyword
        default: tokenCode(kind)
        }
    }

    private static func controlFlowTokenCode(_ kind: TokenKind) -> TokenCode {
        switch kind {
        case .keyword(.if): .ifKeyword
        case .keyword(.for): .forKeyword
        case .keyword(.while): .whileKeyword
        case .keyword(.do): .doKeyword
        default: syntaxPolicyTokenCode(kind)
        }
    }

    private static func syntaxPolicyTokenCode(_ kind: TokenKind) -> TokenCode {
        switch kind {
        case .keyword(.for), .keyword(.while), .keyword(.do): .loopKeyword
        case .keyword(.when): .whenKeyword
        case .softKeyword(.when): .softWhenKeyword
        case .keyword(.dynamic), .keyword(.reified): .companionNameKeyword
        case .keyword(.constructor): .constructorKeyword
        case .softKeyword(.where): .whereKeyword
        case .keyword(.this), .keyword(.super): .constructorDelegationKeyword
        default: statementBoundaryTokenCode(kind)
        }
    }

    private static func pendingInfixTokenCode(_ kind: TokenKind) -> UInt32 {
        let code: UInt32 = switch kind {
        case .backtickedIdentifier: 85
        case .keyword(.this): 86
        case .keyword(.super): 87
        case .keyword(.true), .keyword(.false): 88
        case .keyword(.null): 89
        case .keyword(.if), .keyword(.when), .keyword(.for), .keyword(.while), .keyword(.do):
            controlFlowTokenCode(kind).rawValue
        default: tokenCode(kind).rawValue
        }
        return code | (kind.isLabelName ? 512 : 0)
    }

    private static func tokenCode(_ kind: TokenKind) -> TokenCode {
        switch kind {
        case .symbol(.lessThan): .openAngle
        case .symbol(.greaterThan): .closeAngle
        case .symbol(.at): .at
        case .symbol(.dot): .dot
        case .symbol(.colon): .colon
        case .symbol(.lParen): .openParen
        case .symbol(.rParen): .closeParen
        case .symbol(.lBracket): .openBracket
        case .symbol(.rBracket): .closeBracket
        case .symbol(.lBrace): .openBrace
        case .symbol(.rBrace): .closeBrace
        case .templateExprStart: .templateStart
        case .templateExprEnd: .templateEnd
        case .softKeyword(.context): .context
        case .keyword(.in): .varianceIn
        case .identifier, .backtickedIdentifier: .identifier
        case .symbol(.star): .star
        case .softKeyword(.out): .varianceOut
        case .symbol(.comma): .comma
        case .symbol(.question): .question
        case .symbol(.questionDot): .questionDot
        case .symbol(.doubleColon): .doubleColon
        case .symbol(.assign): .assign
        case .keyword(.fun): .funKeyword
        case .keyword(.object): .objectKeyword
        case .symbol(.semicolon): .semicolon
        case .symbol(.bang): .bang
        case .symbol(.bangBang): .bangBang
        case .keyword(.is): .isKeyword
        case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral, .charLiteral:
            .literal
        case .keyword(.true), .keyword(.false), .keyword(.null), .keyword(.if), .keyword(.when),
             .keyword(.try), .keyword(.throw), .keyword(.return), .keyword(.for), .keyword(.while),
             .keyword(.do), .keyword(.super), .keyword(.this):
            .expressionKeyword
        case .symbol(.plus): .plus
        case .symbol(.minus): .minus
        case .stringQuote, .rawStringQuote, .multiDollarStringQuote, .multiDollarRawStringQuote: .stringStart
        case let .keyword(keyword) where KotlinParser.isDeclarationModifierKeyword(keyword): .modifier
        case let .keyword(keyword) where KotlinParser.isDeclarationKeyword(keyword): .declaration
        case .keyword(.catch): .catchKeyword
        case .keyword(.finally): .finallyKeyword
        case .keyword(.else): .elseKeyword
        case .keyword(.as): .asKeyword
        case .softKeyword(.by): .byKeyword
        case .symbol(.slash): .slash
        case .symbol(.percent): .percent
        case .symbol(.ampAmp): .ampAmp
        case .symbol(.barBar): .barBar
        case .symbol(.equalEqual): .equalEqual
        case .symbol(.bangEqual): .bangEqual
        case .symbol(.tripleEqual): .tripleEqual
        case .symbol(.notTripleEqual): .notTripleEqual
        case .symbol(.lessOrEqual): .lessOrEqual
        case .symbol(.greaterOrEqual): .greaterOrEqual
        case .symbol(.plusAssign): .plusAssign
        case .symbol(.minusAssign): .minusAssign
        case .symbol(.starAssign): .starAssign
        case .symbol(.slashAssign): .slashAssign
        case .symbol(.percentAssign): .percentAssign
        case .symbol(.dotDot): .dotDot
        case .symbol(.dotDotLt): .dotDotLt
        case .symbol(.questionQuestion): .questionQuestion
        case .symbol(.questionColon): .questionColon
        case .symbol(.arrow): .arrow
        case .eof: .eof
        default: .other
        }
    }
}
