struct CaptureVarianceInput: Equatable {
    let outer: UInt8
    let inner: UInt8
}
struct CaptureVarianceResult: Equatable {
    let tag: UInt8
}
struct GlbDecisionInput: Equatable {
    let isEmpty: UInt8
    let allEqual: UInt8
    let containsNothing: UInt8
    let containsNullableNothing: UInt8
    let nullableNothingSubsumesAll: UInt8
}
struct GlbDecisionResult: Equatable {
    let tag: UInt8
}
struct LubNullabilityInput: Equatable {
    let anyMarked: UInt8
    let anyCapable: UInt8
    let baseCapable: UInt8
}
struct LubNullabilityResult: Equatable {
    let tag: UInt8
}
struct NullabilitySubtypeInput: Equatable {
    let lhs: UInt8
    let rhs: UInt8
}
struct NullabilitySubtypeResult: Equatable {
    let tag: UInt8
}
struct ProjectionSubtypeInput: Equatable {
    let lhs: UInt8
    let rhs: UInt8
    let oracleForward: UInt8
    let oracleBackward: UInt8
}
struct ProjectionSubtypeResult: Equatable {
    let tag: UInt8
}
struct NominalAlignmentInput: Equatable {
    let nullabilityOk: UInt8
    let sameSymbol: UInt8
    let reachable: UInt8
}
struct NominalAlignmentResult: Equatable {
    let tag: UInt8
}
struct SafeMemberCallInput: Equatable {
    let lateinitForm: UInt8
    let scopeFunction: UInt8
    let noArgs: UInt8
    let constCallee: UInt8
    let receiverNonNullable: UInt8
}
struct SafeMemberCallResult: Equatable {
    let tag: UInt8
}
struct ClosureCapturePlanInput: Equatable {
    let captureCount: UInt64
    let captureIndex: UInt64
}
struct ClosureCapturePlanResult: Equatable {
    let slotCount: UInt64
    let fieldOffset: UInt64
    let valid: Bool
}
extension ClosureCapturePlanInput: LeanWordRequest {
    static let key: UInt64 = 1294062907229134177
    static let inputWidth = 2
    static let outputWidth = 3
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.captureCount)
        words[start + 1] = UInt64(self.captureIndex)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ClosureCapturePlanResult {
        ClosureCapturePlanResult(slotCount: words[start + 0], fieldOffset: words[start + 1], valid: words[start + 2] == 1)
    }
}
struct CoroutineResumePlanInput: Equatable {
    let isFirstBlock: UInt8
    let hasTransition: UInt8
    let hasThrownResultSlot: UInt8
    let isMutexAcquisition: UInt8
    let hasOverrideSlot: UInt8
    let hasPlanSlot: UInt8
}
struct CoroutineResumePlanResult: Equatable {
    let needsDispatcherEntry: UInt8
    let exceptionRoute: UInt8
    let skipCancellationCheck: UInt8
    let slotSource: UInt8
}
struct NullAssertPlanInput: Equatable {
    let probeCannotBeNull: UInt8
    let hasMessage: UInt8
    let hasPrimitiveUnbox: UInt8
    let hasValueClassUnbox: UInt8
}
struct NullAssertPlanResult: Equatable {
    let probeRoute: UInt8
    let resultRoute: UInt8
}
struct SubstituteNullabilityInput: Equatable {
    let hasCapture: UInt8
    let hasEntry: UInt8
    let nullability: UInt8
    let concreteNullable: UInt8
}
struct SubstituteNullabilityResult: Equatable {
    let outcome: UInt8
}
struct SubtypeDecompositionInput: Equatable {
    let rightIsNullable: UInt8
    let shape: UInt8
}
struct SubtypeDecompositionResult: Equatable {
    let tag: UInt8
}
struct SuspendConversionInput: Equatable {
    let targetIsSuspendFunction: UInt8
    let kind: UInt8
    let isSuspend: UInt8
    let nonNull: UInt8
}
struct SuspendConversionResult: Equatable {
    let tag: UInt8
}
struct FlatStringReturnInput: Equatable {
    let resultIsAggregate: UInt8
    let bridgeable: UInt8
}
struct FlatStringReturnResult: Equatable {
    let mode: UInt8
}
struct PhysicalReprInput: Equatable {
    let isStringStruct: UInt8
}
struct PhysicalReprResult: Equatable {
    let repr: UInt8
}
struct PhysicalFieldIndexInput: Equatable {
    let field: UInt8
}
struct PhysicalFieldIndexResult: Equatable {
    let index: UInt8
}
struct ValueClassReadPlanInput: Equatable {
    let executingConstructorThis: UInt8
    let valueClassReceiver: UInt8
    let nullableUnderlyingReceiver: UInt8
    let nullableUnderlyingRepresentation: UInt8
    let primitivePayloadUnbox: UInt8
    let nullableReferenceBackedReceiver: UInt8
    let nonNullValueClassReceiver: UInt8
    let receiverAlreadyRawPayload: UInt8
}
struct ValueClassReadPlanResult: Equatable {
    let action: UInt8
    let usesZeroClassID: UInt8
}
struct SymbolRecognitionInput: Equatable {
    let first: UInt8
    let second: UInt8
    let third: UInt8
    let fourth: UInt8
    let fifth: UInt8
    let count: UInt8
}
struct SymbolRecognitionResult: Equatable {
    let matched: UInt8
    let consumed: UInt8
    let symbolCode: UInt8
}
struct ExternalCalleeNamesInput: Equatable {
    let kind: UInt8
    let hasValidResolvedSymbol: UInt8
}
struct ExternalCalleeNamesResult: Equatable {
    let alias: UInt8
}
struct EnumEntriesRewriteInput: Equatable {
    let isProperty: UInt8
    let hasEntriesName: UInt8
    let isSynthetic: UInt8
}
struct EnumEntriesRewriteResult: Equatable {
    let eligible: UInt8
}
struct CharacterLiteralRecoveryInput: Equatable {
    let bytes: [UInt8]
}
struct CharacterLiteralRecoveryResult: Equatable {
    let consumed: UInt64
    let closed: UInt8
}
extension CharacterLiteralRecoveryInput: LeanScanRequest {
    static let key: UInt64 = 14222732957695217171
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> CharacterLiteralRecoveryResult {
        CharacterLiteralRecoveryResult(consumed: words[start + 0], closed: UInt8(words[start + 1]))
    }
}
struct BacktickedIdentifierInput: Equatable {
    let bytes: [UInt8]
}
struct BacktickedIdentifierResult: Equatable {
    let endOffset: UInt64
    let needsDiagnostic: UInt8
}
extension BacktickedIdentifierInput: LeanScanRequest {
    static let key: UInt64 = 16870875517430478101
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> BacktickedIdentifierResult {
        BacktickedIdentifierResult(endOffset: words[start + 0], needsDiagnostic: UInt8(words[start + 1]))
    }
}
struct LexerTriviaInput: Equatable {
    let bytes: [UInt8]
    let start: UInt64
}
struct LexerTriviaResult: Equatable {
    let endOffset: UInt64
    let kind: UInt8
}
extension LexerTriviaInput: LeanScanRequest {
    static let key: UInt64 = 15709737217319429540
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.start))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LexerTriviaResult {
        LexerTriviaResult(endOffset: words[start + 0], kind: UInt8(words[start + 1]))
    }
}
struct BoxingDecisionInput: Equatable {
    let sourceCategory: UInt64
    let sourcePrimitive: UInt64
    let targetIsPrimitiveNonNull: Bool
    let targetPrimitive: UInt64
    let targetIsPrimitiveNullable: Bool
    let targetIsNonNullStringStruct: Bool
}
struct BoxingDecisionResult: Equatable {
    let unbox: Bool
    let boxForCopy: Bool
}
extension BoxingDecisionInput: LeanWordRequest {
    static let key: UInt64 = 16804026629742304917
    static let inputWidth = 6
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.sourceCategory)
        words[start + 1] = UInt64(self.sourcePrimitive)
        words[start + 2] = self.targetIsPrimitiveNonNull ? 1 : 0
        words[start + 3] = UInt64(self.targetPrimitive)
        words[start + 4] = self.targetIsPrimitiveNullable ? 1 : 0
        words[start + 5] = self.targetIsNonNullStringStruct ? 1 : 0
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> BoxingDecisionResult {
        BoxingDecisionResult(unbox: words[start + 0] == 1, boxForCopy: words[start + 1] == 1)
    }
}
struct PoolPlacementInput: Equatable {
    let occupied: UInt16
    let existing: UInt16
    let tag: UInt8
}
struct PoolPlacementResult: Equatable {
    let index: UInt16
    let slots: UInt8
}
struct MethodUpperBoundSetsInput: Equatable {
    let words: [UInt64]
}
struct MethodUpperBoundSetsResult: Equatable {
    let matched: UInt8
    let valid: UInt8
}
extension MethodUpperBoundSetsInput: LeanScanRequest {
    static let key: UInt64 = 345967369388628441
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MethodUpperBoundSetsResult {
        MethodUpperBoundSetsResult(matched: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct MethodTypeParameterBoundsInput: Equatable {
    let words: [UInt64]
    let binderCount: UInt64
    let classBinderCount: UInt64
    let defaultBound: UInt64
}
struct MethodTypeParameterBoundsResult: Equatable {
    let valid: Bool
    let bounds: [UInt64]
}
extension MethodTypeParameterBoundsInput: LeanScanRequest {
    static let key: UInt64 = 8762642886675331088
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.binderCount))
        words.append(UInt64(self.classBinderCount))
        words.append(UInt64(self.defaultBound))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MethodTypeParameterBoundsResult {
        MethodTypeParameterBoundsResult(valid: words[start + 0] == 1, bounds: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct SuppressionRangeInput: Equatable {
    let words: [UInt64]
}
struct SuppressionRangeResult: Equatable {
    let suppressed: UInt8
    let valid: UInt8
}
extension SuppressionRangeInput: LeanScanRequest {
    static let key: UInt64 = 17052541033665175041
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SuppressionRangeResult {
        SuppressionRangeResult(suppressed: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct DiagnosticOverflowInput: Equatable {
    let hasNotice: UInt8
    let noticeIsError: UInt8
    let droppedIsError: UInt8
}
struct DiagnosticOverflowResult: Equatable {
    let action: UInt8
}
struct LocalSlotAllocationInput: Equatable {
    let nextSlot: UInt64
    let width: UInt64
}
struct LocalSlotAllocationResult: Equatable {
    let next: UInt64
}
extension LocalSlotAllocationInput: LeanWordRequest {
    static let key: UInt64 = 5849262259798153089
    static let inputWidth = 2
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.nextSlot)
        words[start + 1] = UInt64(self.width)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> LocalSlotAllocationResult {
        LocalSlotAllocationResult(next: words[start + 0])
    }
}
struct ClosureWritesPreserveInput: Equatable {
    let words: [UInt64]
}
struct ClosureWritesPreserveResult: Equatable {
    let preserve: UInt8
    let valid: UInt8
}
extension ClosureWritesPreserveInput: LeanScanRequest {
    static let key: UInt64 = 15545482074951423740
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ClosureWritesPreserveResult {
        ClosureWritesPreserveResult(preserve: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct FunctionSubtypeInput: Equatable {
    let words: [UInt64]
}
struct FunctionSubtypeResult: Equatable {
    let accepted: UInt8
    let valid: UInt8
}
extension FunctionSubtypeInput: LeanScanRequest {
    static let key: UInt64 = 16326184891845560551
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FunctionSubtypeResult {
        FunctionSubtypeResult(accepted: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct MaxStackBoundInput: Equatable {
    let words: [UInt64]
}
struct MaxStackBoundResult: Equatable {
    let requirement: UInt64
    let valid: UInt8
}
extension MaxStackBoundInput: LeanScanRequest {
    static let key: UInt64 = 2986402764778945864
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MaxStackBoundResult {
        MaxStackBoundResult(requirement: words[start + 0], valid: UInt8(words[start + 1]))
    }
}
struct SpillSlotLayoutInput: Equatable {
    let words: [UInt64]
}
struct SpillSlotLayoutResult: Equatable {
    let valid: UInt8
    let slots: [UInt64]
}
extension SpillSlotLayoutInput: LeanScanRequest {
    static let key: UInt64 = 16472874716453999839
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SpillSlotLayoutResult {
        SpillSlotLayoutResult(valid: UInt8(words[start + 0]), slots: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct LoopExitInitializationInput: Equatable {
    let words: [UInt64]
}
struct LoopExitInitializationResult: Equatable {
    let confirmed: UInt8
    let valid: UInt8
}
extension LoopExitInitializationInput: LeanScanRequest {
    static let key: UInt64 = 8348370860810269784
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LoopExitInitializationResult {
        LoopExitInitializationResult(confirmed: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct ExceptionGuardInput: Equatable {
    let words: [UInt64]
}
struct ExceptionGuardResult: Equatable {
    let valid: UInt8
    let output: [UInt64]
}
extension ExceptionGuardInput: LeanScanRequest {
    static let key: UInt64 = 10823673108182649471
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ExceptionGuardResult {
        ExceptionGuardResult(valid: UInt8(words[start + 0]), output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct InlineThrowRouteInput: Equatable {
    let words: [UInt64]
}
struct InlineThrowRouteResult: Equatable {
    let valid: UInt8
    let actions: [UInt64]
}
extension InlineThrowRouteInput: LeanScanRequest {
    static let key: UInt64 = 5893828295119246019
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineThrowRouteResult {
        InlineThrowRouteResult(valid: UInt8(words[start + 0]), actions: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct FlatStringArgumentInput: Equatable {
    let words: [UInt64]
}
struct FlatStringArgumentResult: Equatable {
    let valid: UInt8
    let output: [UInt64]
}
extension FlatStringArgumentInput: LeanScanRequest {
    static let key: UInt64 = 11232821174509915809
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FlatStringArgumentResult {
        FlatStringArgumentResult(valid: UInt8(words[start + 0]), output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct LabeledLambdaBindingInput: Equatable {
    let words: [UInt64]
}
struct LabeledLambdaBindingResult: Equatable {
    let binds: UInt8
    let valid: UInt8
}
extension LabeledLambdaBindingInput: LeanScanRequest {
    static let key: UInt64 = 14403812676728744935
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LabeledLambdaBindingResult {
        LabeledLambdaBindingResult(binds: UInt8(words[start + 0]), valid: UInt8(words[start + 1]))
    }
}
struct TypeAliasCyclesInput: Equatable {
    let words: [UInt64]
}
struct TypeAliasCyclesResult: Equatable {
    let valid: UInt8
    let cyclic: [UInt64]
}
extension TypeAliasCyclesInput: LeanScanRequest {
    static let key: UInt64 = 13830894723004922954
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TypeAliasCyclesResult {
        TypeAliasCyclesResult(valid: UInt8(words[start + 0]), cyclic: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct KIRLabelVerificationInput: Equatable {
    let words: [UInt64]
}
struct KIRLabelVerificationResult: Equatable {
    let valid: UInt8
    let failures: [UInt64]
}
extension KIRLabelVerificationInput: LeanScanRequest {
    static let key: UInt64 = 11037578596896942424
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KIRLabelVerificationResult {
        KIRLabelVerificationResult(valid: UInt8(words[start + 0]), failures: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ProtoVarintInput: Equatable {
    let bytes: [UInt8]
}
struct ProtoVarintResult: Equatable {
    let outcome: UInt8
    let consumed: UInt64
    let value: UInt64
}
extension ProtoVarintInput: LeanScanRequest {
    static let key: UInt64 = 4512014057383992475
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ProtoVarintResult {
        ProtoVarintResult(outcome: UInt8(words[start + 0]), consumed: words[start + 1], value: words[start + 2])
    }
}
struct IntegerLiteralInput: Equatable {
    let bytes: [UInt8]
    let kind: UInt8
}
struct IntegerLiteralResult: Equatable {
    let outcome: UInt8
    let bits: UInt64
}
extension IntegerLiteralInput: LeanScanRequest {
    static let key: UInt64 = 17311552618003623356
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.kind))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> IntegerLiteralResult {
        IntegerLiteralResult(outcome: UInt8(words[start + 0]), bits: words[start + 1])
    }
}
struct ReifiedPatchPlanInput: Equatable {
    let operation: UInt8
    let placeholderOpcode: UInt8
    let dimensions: UInt8
    let hasTypeArgument: UInt8
    let typeNullable: UInt8
    let markerNullable: UInt8
    let classCheckSupported: UInt8
    let stackMapHasNull: UInt8
}
struct ReifiedPatchPlanResult: Equatable {
    let action: UInt8
}
struct JVMReifiedTypeInput: Equatable {
    let shape: UInt8
}
struct JVMReifiedTypeResult: Equatable {
    let step: UInt8
}
struct LambdaBodyPlanStatementInput: Equatable {
    let bytes: [UInt8]
}
struct LambdaBodyPlanStatementResult: Equatable {
    let output: [UInt64]
}
extension LambdaBodyPlanStatementInput: LeanScanRequest {
    static let key: UInt64 = 7287165317301730202
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LambdaBodyPlanStatementResult {
        LambdaBodyPlanStatementResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LambdaBodyPlanBlockInput: Equatable {
    let rangeCount: UInt64
    let statementCount: UInt64
    let hasStatementOnly: UInt8
    let firstRangeAtZero: UInt8
    let firstPlainExpression: UInt8
}
struct LambdaBodyPlanBlockResult: Equatable {
    let action: UInt8
}
extension LambdaBodyPlanBlockInput: LeanWordRequest {
    static let key: UInt64 = 1109888659837467762
    static let inputWidth = 5
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.rangeCount)
        words[start + 1] = UInt64(self.statementCount)
        words[start + 2] = UInt64(self.hasStatementOnly)
        words[start + 3] = UInt64(self.firstRangeAtZero)
        words[start + 4] = UInt64(self.firstPlainExpression)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> LambdaBodyPlanBlockResult {
        LambdaBodyPlanBlockResult(action: UInt8(words[start + 0]))
    }
}
struct LambdaBodyRangesInput: Equatable {
    let words: [UInt64]
}
struct LambdaBodyRangesResult: Equatable {
    let output: [UInt64]
}
extension LambdaBodyRangesInput: LeanScanRequest {
    static let key: UInt64 = 6116241429627070565
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LambdaBodyRangesResult {
        LambdaBodyRangesResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LambdaDestructuringCloseInput: Equatable {
    let words: [UInt64]
}
struct LambdaDestructuringCloseResult: Equatable {
    let output: [UInt64]
}
extension LambdaDestructuringCloseInput: LeanScanRequest {
    static let key: UInt64 = 3503495807558582278
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LambdaDestructuringCloseResult {
        LambdaDestructuringCloseResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LambdaDestructuringInput: Equatable {
    let words: [UInt64]
}
struct LambdaDestructuringResult: Equatable {
    let output: [UInt64]
}
extension LambdaDestructuringInput: LeanScanRequest {
    static let key: UInt64 = 18197023041187162046
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LambdaDestructuringResult {
        LambdaDestructuringResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LambdaParamSegmentInput: Equatable {
    let words: [UInt64]
}
struct LambdaParamSegmentResult: Equatable {
    let output: [UInt64]
}
extension LambdaParamSegmentInput: LeanScanRequest {
    static let key: UInt64 = 3418057007006831410
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LambdaParamSegmentResult {
        LambdaParamSegmentResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ControlFlowBlocksInput: Equatable {
    let words: [UInt64]
}
struct ControlFlowBlocksResult: Equatable {
    let output: [UInt64]
}
extension ControlFlowBlocksInput: LeanScanRequest {
    static let key: UInt64 = 12643035627050710322
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ControlFlowBlocksResult {
        ControlFlowBlocksResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibIrIndexInput: Equatable {
    let words: [UInt64]
}
struct KlibIrIndexResult: Equatable {
    let output: [UInt64]
}
extension KlibIrIndexInput: LeanScanRequest {
    static let key: UInt64 = 8072820372479788234
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibIrIndexResult {
        KlibIrIndexResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibUVarintInput: Equatable {
    let bytes: [UInt8]
}
struct KlibUVarintResult: Equatable {
    let outcome: UInt8
    let consumed: UInt64
    let value: UInt32
}
extension KlibUVarintInput: LeanScanRequest {
    static let key: UInt64 = 4059520099265529508
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibUVarintResult {
        KlibUVarintResult(outcome: UInt8(words[start + 0]), consumed: words[start + 1], value: UInt32(words[start + 2]))
    }
}
struct KlibBinaryEncodingInput: Equatable {
    let code: UInt64
    let usesZigZag: UInt8
}
struct KlibBinaryEncodingResult: Equatable {
    let first: UInt64
    let second: UInt64
    let start: UInt64
    let finish: UInt64
    let projectionIsStar: UInt64
    let projectionOrdinal: UInt64
    let projectionTypeIndex: UInt64
}
extension KlibBinaryEncodingInput: LeanWordRequest {
    static let key: UInt64 = 6046108913638086756
    static let inputWidth = 2
    static let outputWidth = 7
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.code)
        words[start + 1] = UInt64(self.usesZigZag)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> KlibBinaryEncodingResult {
        KlibBinaryEncodingResult(first: words[start + 0], second: words[start + 1], start: words[start + 2], finish: words[start + 3], projectionIsStar: words[start + 4], projectionOrdinal: words[start + 5], projectionTypeIndex: words[start + 6])
    }
}
struct ProtoFixed32Input: Equatable {
    let bytes: [UInt8]
}
struct ProtoFixed32Result: Equatable {
    let success: Bool
    let consumed: UInt8
    let value: UInt32
}
extension ProtoFixed32Input: LeanScanRequest {
    static let key: UInt64 = 6805157903309526678
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ProtoFixed32Result {
        ProtoFixed32Result(success: words[start + 0] == 1, consumed: UInt8(words[start + 1]), value: UInt32(words[start + 2]))
    }
}
struct IntegerNarrowingInput: Equatable {
    let operation: UInt8
    let resultKind: UInt8
}
struct IntegerNarrowingResult: Equatable {
    let plan: UInt16
}
struct JVMNumericConversionInput: Equatable {
    let sourceTag: UInt8
    let targetTag: UInt8
}
struct JVMNumericConversionResult: Equatable {
    let plan: UInt32
}
struct JVMAnnotationPrimitiveInput: Equatable {
    let sourceTag: UInt8
    let targetTag: UInt8
    let isTaggedIntegral: UInt8
    let intBits: UInt32
}
struct JVMAnnotationPrimitiveResult: Equatable {
    let decision: UInt8
}
struct JVMNarrowingOpcodeInput: Equatable {
    let tag: UInt8
}
struct JVMNarrowingOpcodeResult: Equatable {
    let opcode: UInt8
}
struct JVMMetadataMemberSignatureInput: Equatable {
    let flags: UInt32
    let hasReceiver: UInt8
}
struct JVMMetadataMemberSignatureResult: Equatable {
    let eligibility: UInt8
}
struct OverrideVisibilityInput: Equatable {
    let child: UInt8
    let base: UInt8
}
struct OverrideVisibilityResult: Equatable {
    let comparison: UInt8
}
struct ExpressionStartInput: Equatable {
    let token: UInt8
}
struct ExpressionStartResult: Equatable {
    let canStart: UInt8
}
struct BinaryOperatorInput: Equatable {
    let token: UInt8
    let identifier: UInt8
}
struct BinaryOperatorResult: Equatable {
    let operatorCode: UInt8
}
struct BinaryPrecedenceInput: Equatable {
    let op: UInt8
}
struct BinaryPrecedenceResult: Equatable {
    let precedence: UInt8
}
struct AnnotationUseSiteTargetInput: Equatable {
    let category: UInt8
    let target: UInt8
}
struct AnnotationUseSiteTargetResult: Equatable {
    let site: UInt8
}
struct BinaryRightAssociativeInput: Equatable {
    let op: UInt8
}
struct BinaryRightAssociativeResult: Equatable {
    let rightAssociative: UInt8
}
struct JVMBranchPatchInput: Equatable {
    let codeSize: UInt64
    let opcodePC: UInt64
    let targetPC: UInt64
    let wide: UInt8
}
struct JVMBranchPatchResult: Equatable {
    let operand: UInt64
}
extension JVMBranchPatchInput: LeanWordRequest {
    static let key: UInt64 = 12930696519606037797
    static let inputWidth = 4
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.codeSize)
        words[start + 1] = UInt64(self.opcodePC)
        words[start + 2] = UInt64(self.targetPC)
        words[start + 3] = UInt64(self.wide)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> JVMBranchPatchResult {
        JVMBranchPatchResult(operand: words[start + 0])
    }
}
struct ThrownChannelPlanInput: Equatable {
    let hasSlot: UInt8
    let hasResult: UInt8
    let hasCopyTarget: UInt8
}
struct ThrownChannelPlanResult: Equatable {
    let planCode: UInt8
}
struct ProjectionCompositionInput: Equatable {
    let unused: UInt8
}
struct ProjectionCompositionResult: Equatable {
    let table: UInt64
}
extension ProjectionCompositionInput: LeanWordRequest {
    static let key: UInt64 = 182606473874823794
    static let inputWidth = 1
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.unused)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ProjectionCompositionResult {
        ProjectionCompositionResult(table: words[start + 0])
    }
}
struct IndexedAccessControlInput: Equatable {
    let stage: UInt8
    let atClose: UInt8
    let atComma: UInt8
    let parseSucceeded: UInt8
    let hasIndices: UInt8
}
struct IndexedAccessControlResult: Equatable {
    let packed: UInt64
}
extension IndexedAccessControlInput: LeanWordRequest {
    static let key: UInt64 = 12334117907138675854
    static let inputWidth = 5
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.stage)
        words[start + 1] = UInt64(self.atClose)
        words[start + 2] = UInt64(self.atComma)
        words[start + 3] = UInt64(self.parseSucceeded)
        words[start + 4] = UInt64(self.hasIndices)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> IndexedAccessControlResult {
        IndexedAccessControlResult(packed: words[start + 0])
    }
}
struct DeclarationVisibilityPlanInput: Equatable {
    let mask: UInt8
}
struct DeclarationVisibilityPlanResult: Equatable {
    let packed: UInt64
}
extension DeclarationVisibilityPlanInput: LeanWordRequest {
    static let key: UInt64 = 17721492685737159837
    static let inputWidth = 1
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.mask)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> DeclarationVisibilityPlanResult {
        DeclarationVisibilityPlanResult(packed: words[start + 0])
    }
}
struct AccessorVisibilityInput: Equatable {
    let property: UInt8
    let getter: UInt8
    let setter: UInt8
}
struct AccessorVisibilityResult: Equatable {
    let violations: UInt8
}
struct ComposeMaskPlanInput: Equatable {
    let paramCount: UInt64
    let hasDefault: UInt8
    let maskCount: UInt64
}
struct ComposeMaskPlanResult: Equatable {
    let valid: UInt8
    let changes: UInt64
    let defaults: UInt64
}
extension ComposeMaskPlanInput: LeanWordRequest {
    static let key: UInt64 = 4776138465240879231
    static let inputWidth = 3
    static let outputWidth = 3
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.paramCount)
        words[start + 1] = UInt64(self.hasDefault)
        words[start + 2] = UInt64(self.maskCount)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ComposeMaskPlanResult {
        ComposeMaskPlanResult(valid: UInt8(words[start + 0]), changes: words[start + 1], defaults: words[start + 2])
    }
}
struct LEB128UnsignedInput: Equatable {
    let value: UInt64
}
struct LEB128UnsignedResult: Equatable {
    let b0: UInt64
    let b1: UInt64
    let b2: UInt64
    let b3: UInt64
    let b4: UInt64
    let b5: UInt64
    let b6: UInt64
    let b7: UInt64
    let b8: UInt64
    let b9: UInt64
    let count: UInt64
}
extension LEB128UnsignedInput: LeanWordRequest {
    static let key: UInt64 = 16968313062170967476
    static let inputWidth = 1
    static let outputWidth = 11
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.value)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> LEB128UnsignedResult {
        LEB128UnsignedResult(b0: words[start + 0], b1: words[start + 1], b2: words[start + 2], b3: words[start + 3], b4: words[start + 4], b5: words[start + 5], b6: words[start + 6], b7: words[start + 7], b8: words[start + 8], b9: words[start + 9], count: words[start + 10])
    }
}
struct LEB128SignedInput: Equatable {
    let bits: UInt64
}
struct LEB128SignedResult: Equatable {
    let b0: UInt64
    let b1: UInt64
    let b2: UInt64
    let b3: UInt64
    let b4: UInt64
    let b5: UInt64
    let b6: UInt64
    let b7: UInt64
    let b8: UInt64
    let b9: UInt64
    let count: UInt64
}
extension LEB128SignedInput: LeanWordRequest {
    static let key: UInt64 = 12897882972493653605
    static let inputWidth = 1
    static let outputWidth = 11
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.bits)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> LEB128SignedResult {
        LEB128SignedResult(b0: words[start + 0], b1: words[start + 1], b2: words[start + 2], b3: words[start + 3], b4: words[start + 4], b5: words[start + 5], b6: words[start + 6], b7: words[start + 7], b8: words[start + 8], b9: words[start + 9], count: words[start + 10])
    }
}
struct DefaultMaskLayoutInput: Equatable {
    let paramCount: UInt64
    let layoutCount: UInt64
}
struct DefaultMaskLayoutResult: Equatable {
    let output: [UInt64]
}
extension DefaultMaskLayoutInput: LeanScanRequest {
    static let key: UInt64 = 16809554280500871807
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = []
        words.append(UInt64(self.paramCount))
        words.append(UInt64(self.layoutCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DefaultMaskLayoutResult {
        DefaultMaskLayoutResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct VerificationTypeTagInput: Equatable {
    let isHandlerSlot: UInt8
    let uninitializedCell: UInt64
    let isThis: UInt8
    let kindCell: UInt64
}
struct VerificationTypeTagResult: Equatable {
    let tag: UInt64
    let aux: UInt64
}
extension VerificationTypeTagInput: LeanWordRequest {
    static let key: UInt64 = 14382438247092984508
    static let inputWidth = 4
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.isHandlerSlot)
        words[start + 1] = UInt64(self.uninitializedCell)
        words[start + 2] = UInt64(self.isThis)
        words[start + 3] = UInt64(self.kindCell)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> VerificationTypeTagResult {
        VerificationTypeTagResult(tag: words[start + 0], aux: words[start + 1])
    }
}
struct ValueClassCarrierInput: Equatable {
    let nullable: UInt8
    let underlyingIsReference: UInt8
    let underlyingIsNullable: UInt8
}
struct ValueClassCarrierResult: Equatable {
    let code: UInt64
}
extension ValueClassCarrierInput: LeanWordRequest {
    static let key: UInt64 = 9920228075447826070
    static let inputWidth = 3
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.nullable)
        words[start + 1] = UInt64(self.underlyingIsReference)
        words[start + 2] = UInt64(self.underlyingIsNullable)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ValueClassCarrierResult {
        ValueClassCarrierResult(code: words[start + 0])
    }
}
struct SuspendArgumentReshapeInput: Equatable {
    let argCount: UInt64
    let masks: UInt64
}
struct SuspendArgumentReshapeResult: Equatable {
    let indices: [UInt64]
}
extension SuspendArgumentReshapeInput: LeanScanRequest {
    static let key: UInt64 = 1465266273601132497
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = []
        words.append(UInt64(self.argCount))
        words.append(UInt64(self.masks))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SuspendArgumentReshapeResult {
        SuspendArgumentReshapeResult(indices: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct AdaptedReferenceRoutingInput: Equatable {
    let values: [UInt64]
}
struct AdaptedReferenceRoutingResult: Equatable {
    let valid: UInt8
    let routes: [UInt64]
}
extension AdaptedReferenceRoutingInput: LeanScanRequest {
    static let key: UInt64 = 4632581626650194045
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> AdaptedReferenceRoutingResult {
        AdaptedReferenceRoutingResult(valid: UInt8(words[start + 0]), routes: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct GCFrameExitInput: Equatable {
    let rootFrameInstalled: UInt8
    let handoffReturn: UInt8
    let exceptional: UInt8
}
struct GCFrameExitResult: Equatable {
    let exitCount: UInt64
    let handoffPending: UInt8
    let events: [UInt64]
}
extension GCFrameExitInput: LeanScanRequest {
    static let key: UInt64 = 9190388684566313210
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = []
        words.append(UInt64(self.rootFrameInstalled))
        words.append(UInt64(self.handoffReturn))
        words.append(UInt64(self.exceptional))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> GCFrameExitResult {
        GCFrameExitResult(exitCount: words[start + 0], handoffPending: UInt8(words[start + 1]), events: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct CoroutineReachabilityScanInput: Equatable {
    let values: [UInt64]
}
struct CoroutineReachabilityScanResult: Equatable {
    let valid: UInt8
    let order: [UInt64]
}
extension CoroutineReachabilityScanInput: LeanScanRequest {
    static let key: UInt64 = 4303118205301977077
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> CoroutineReachabilityScanResult {
        CoroutineReachabilityScanResult(valid: UInt8(words[start + 0]), order: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct FreshFlowOwnershipInput: Equatable {
    let words: [UInt64]
}
struct FreshFlowOwnershipResult: Equatable {
    let valid: UInt8
    let functions: [UInt64]
}
extension FreshFlowOwnershipInput: LeanScanRequest {
    static let key: UInt64 = 12448573159248661856
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FreshFlowOwnershipResult {
        FreshFlowOwnershipResult(valid: UInt8(words[start + 0]), functions: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct GCRootClearanceScanInput: Equatable {
    let values: [UInt64]
}
struct GCRootClearanceScanResult: Equatable {
    let valid: UInt8
    let plan: [UInt64]
}
extension GCRootClearanceScanInput: LeanScanRequest {
    static let key: UInt64 = 6526750172027351032
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> GCRootClearanceScanResult {
        GCRootClearanceScanResult(valid: UInt8(words[start + 0]), plan: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ConstantIntegerArithmeticInput: Equatable {
    let widthCode: UInt8
    let opCode: UInt8
    let lhs: UInt64
    let rhs: UInt64
}
struct ConstantIntegerArithmeticResult: Equatable {
    let valid: UInt8
    let value: UInt64
}
extension ConstantIntegerArithmeticInput: LeanWordRequest {
    static let key: UInt64 = 10771543634227364679
    static let inputWidth = 4
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.widthCode)
        words[start + 1] = UInt64(self.opCode)
        words[start + 2] = UInt64(self.lhs)
        words[start + 3] = UInt64(self.rhs)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ConstantIntegerArithmeticResult {
        ConstantIntegerArithmeticResult(valid: UInt8(words[start + 0]), value: words[start + 1])
    }
}
struct InlineExpansionBudgetInput: Equatable {
    let values: [UInt64]
}
struct InlineExpansionBudgetResult: Equatable {
    let valid: UInt8
    let output: [UInt64]
}
extension InlineExpansionBudgetInput: LeanScanRequest {
    static let key: UInt64 = 15228766566595348770
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineExpansionBudgetResult {
        InlineExpansionBudgetResult(valid: UInt8(words[start + 0]), output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct WasmControlFlowIntervalsScanInput: Equatable {
    let values: [UInt64]
}
struct WasmControlFlowIntervalsScanResult: Equatable {
    let valid: UInt8
    let output: [UInt64]
}
extension WasmControlFlowIntervalsScanInput: LeanScanRequest {
    static let key: UInt64 = 138207344957605903
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WasmControlFlowIntervalsScanResult {
        WasmControlFlowIntervalsScanResult(valid: UInt8(words[start + 0]), output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct WasmTypeImportFunctionScanInput: Equatable {
    let words: [UInt64]
    let sectionID: UInt8
}
struct WasmTypeImportFunctionScanResult: Equatable {
    let valid: UInt8
    let bytes: [UInt64]
}
extension WasmTypeImportFunctionScanInput: LeanScanRequest {
    static let key: UInt64 = 3932378943695951840
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.sectionID))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WasmTypeImportFunctionScanResult {
        WasmTypeImportFunctionScanResult(valid: UInt8(words[start + 0]), bytes: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct PropertyAccessorSlotsScanInput: Equatable {
    let values: [UInt64]
}
struct PropertyAccessorSlotsScanResult: Equatable {
    let valid: UInt8
    let output: [UInt64]
}
extension PropertyAccessorSlotsScanInput: LeanScanRequest {
    static let key: UInt64 = 11832405168233213330
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(values.count)]
        words.append(contentsOf: self.values)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> PropertyAccessorSlotsScanResult {
        PropertyAccessorSlotsScanResult(valid: UInt8(words[start + 0]), output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct StackMapFramesScanInput: Equatable {
    let pcs: [UInt64]
}
struct StackMapFramesScanResult: Equatable {
    let output: [UInt64]
}
extension StackMapFramesScanInput: LeanScanRequest {
    static let key: UInt64 = 13880741780360779189
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(pcs.count)]
        words.append(contentsOf: self.pcs)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StackMapFramesScanResult {
        StackMapFramesScanResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct JVMClassSignatureScanInput: Equatable {
    let bytes: [UInt8]
}
struct JVMClassSignatureScanResult: Equatable {
    let valid: UInt8
    let spans: [UInt64]
}
extension JVMClassSignatureScanInput: LeanScanRequest {
    static let key: UInt64 = 17940427228140854148
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> JVMClassSignatureScanResult {
        JVMClassSignatureScanResult(valid: UInt8(words[start + 0]), spans: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct DoWhileScanInput: Equatable {
    let tokens: [UInt64]
    let startIndex: UInt64
}
struct DoWhileScanResult: Equatable {
    let encoded: UInt64
}
extension DoWhileScanInput: LeanScanRequest {
    static let key: UInt64 = 8159048640086741376
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        words.append(UInt64(self.startIndex))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DoWhileScanResult {
        DoWhileScanResult(encoded: words[start + 0])
    }
}
struct EnumHeaderScanInput: Equatable {
    let words: [UInt64]
}
struct EnumHeaderScanResult: Equatable {
    let bodyFound: UInt8
    let index: UInt64
}
extension EnumHeaderScanInput: LeanScanRequest {
    static let key: UInt64 = 2405547649894285522
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> EnumHeaderScanResult {
        EnumHeaderScanResult(bodyFound: UInt8(words[start + 0]), index: words[start + 1])
    }
}
struct NamedTypeScanInput: Equatable {
    let pairs: [UInt64]
}
struct NamedTypeScanResult: Equatable {
    let success: UInt8
    let consumed: UInt64
    let nullable: UInt8
    let segments: UInt64
}
extension NamedTypeScanInput: LeanScanRequest {
    static let key: UInt64 = 18348698888876936725
    static let outputWidth = 4
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(pairs.count)]
        words.append(contentsOf: self.pairs)
        return words
    }
    static var fixedOutputWidth: Int { 4 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> NamedTypeScanResult {
        NamedTypeScanResult(success: UInt8(words[start + 0]), consumed: words[start + 1], nullable: UInt8(words[start + 2]), segments: words[start + 3])
    }
}
struct InlineAccessorScanInput: Equatable {
    let tokens: [UInt64]
    let sibling: UInt8
}
struct InlineAccessorScanResult: Equatable {
    let position: UInt64
}
extension InlineAccessorScanInput: LeanScanRequest {
    static let key: UInt64 = 7491024883668192756
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        words.append(UInt64(self.sibling))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineAccessorScanResult {
        InlineAccessorScanResult(position: words[start + 0])
    }
}
struct ObjectAccessorScanInput: Equatable {
    let tokens: [UInt64]
    let startIndex: UInt64
    let allowIncomplete: UInt8
}
struct ObjectAccessorScanResult: Equatable {
    let position: UInt64
}
extension ObjectAccessorScanInput: LeanScanRequest {
    static let key: UInt64 = 3236807803844973920
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        words.append(UInt64(self.startIndex))
        words.append(UInt64(self.allowIncomplete))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ObjectAccessorScanResult {
        ObjectAccessorScanResult(position: words[start + 0])
    }
}
struct InlineBodyScanInput: Equatable {
    let words: [UInt64]
    let flags: UInt64
}
struct InlineBodyScanResult: Equatable {
    let consumed: UInt64
}
extension InlineBodyScanInput: LeanScanRequest {
    static let key: UInt64 = 3139977521502276204
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.flags))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineBodyScanResult {
        InlineBodyScanResult(consumed: words[start + 0])
    }
}
struct ContextParamsScanInput: Equatable {
    let tokens: [UInt64]
}
struct ContextParamsScanResult: Equatable {
    let output: [UInt64]
}
extension ContextParamsScanInput: LeanScanRequest {
    static let key: UInt64 = 10346090222278497750
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ContextParamsScanResult {
        ContextParamsScanResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct MangledTypeParameterIDsInput: Equatable {
    let bytes: [UInt8]
}
struct MangledTypeParameterIDsResult: Equatable {
    let words: [UInt64]
}
extension MangledTypeParameterIDsInput: LeanScanRequest {
    static let key: UInt64 = 1298536050020693771
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MangledTypeParameterIDsResult {
        MangledTypeParameterIDsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct JvmOverloadsPlanInput: Equatable {
    let bytes: [UInt8]
    let parameterCount: UInt64
}
struct JvmOverloadsPlanResult: Equatable {
    let words: [UInt64]
}
extension JvmOverloadsPlanInput: LeanScanRequest {
    static let key: UInt64 = 10089655275913813761
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.parameterCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> JvmOverloadsPlanResult {
        JvmOverloadsPlanResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct MetroQualifierKeyInput: Equatable {
    let bytes: [UInt8]
}
struct MetroQualifierKeyResult: Equatable {
    let words: [UInt64]
}
extension MetroQualifierKeyInput: LeanScanRequest {
    static let key: UInt64 = 181598225460661376
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MetroQualifierKeyResult {
        MetroQualifierKeyResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ErasedBridgeChecksInput: Equatable {
    let bytes: [UInt8]
    let nodeCount: UInt64
    let startRaw: UInt64
    let mode: UInt64
}
struct ErasedBridgeChecksResult: Equatable {
    let words: [UInt64]
}
extension ErasedBridgeChecksInput: LeanScanRequest {
    static let key: UInt64 = 11133429230300298603
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.nodeCount))
        words.append(UInt64(self.startRaw))
        words.append(UInt64(self.mode))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ErasedBridgeChecksResult {
        ErasedBridgeChecksResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct IntroducedAtPlansInput: Equatable {
    let bytes: [UInt8]
    let parameterCount: UInt64
    let versionCount: UInt64
    let hasJvmOverloads: UInt64
}
struct IntroducedAtPlansResult: Equatable {
    let words: [UInt64]
}
extension IntroducedAtPlansInput: LeanScanRequest {
    static let key: UInt64 = 17369894736282960507
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.parameterCount))
        words.append(UInt64(self.versionCount))
        words.append(UInt64(self.hasJvmOverloads))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> IntroducedAtPlansResult {
        IntroducedAtPlansResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ComparableCharComponentsInput: Equatable {
    let bytes: [UInt8]
    let candidateCount: UInt64
    let edgeCount: UInt64
    let badCount: UInt64
}
struct ComparableCharComponentsResult: Equatable {
    let words: [UInt64]
}
extension ComparableCharComponentsInput: LeanScanRequest {
    static let key: UInt64 = 5725094308085006713
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.candidateCount))
        words.append(UInt64(self.edgeCount))
        words.append(UInt64(self.badCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ComparableCharComponentsResult {
        ComparableCharComponentsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct DeprecationSeverityInput: Equatable {
    let apiVersion: UInt64
    let explicitLevel: UInt64
    let thresholdsPresent: UInt64
    let warningSince: UInt64
    let errorSince: UInt64
    let hiddenSince: UInt64
}
struct DeprecationSeverityResult: Equatable {
    let words: [UInt64]
}
extension DeprecationSeverityInput: LeanScanRequest {
    static let key: UInt64 = 17475751234448686791
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = []
        words.append(UInt64(self.apiVersion))
        words.append(UInt64(self.explicitLevel))
        words.append(UInt64(self.thresholdsPresent))
        words.append(UInt64(self.warningSince))
        words.append(UInt64(self.errorSince))
        words.append(UInt64(self.hiddenSince))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DeprecationSeverityResult {
        DeprecationSeverityResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct OptInFirstDiagnosticsInput: Equatable {
    let bytes: [UInt8]
    let requirementCount: UInt64
}
struct OptInFirstDiagnosticsResult: Equatable {
    let words: [UInt64]
}
extension OptInFirstDiagnosticsInput: LeanScanRequest {
    static let key: UInt64 = 7533346091423418855
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.requirementCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> OptInFirstDiagnosticsResult {
        OptInFirstDiagnosticsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct InterpreterGraphInput: Equatable {
    let bytes: [UInt8]
    let functionCount: UInt64
    let entryIndex: UInt64
}
struct InterpreterGraphResult: Equatable {
    let words: [UInt64]
}
extension InterpreterGraphInput: LeanScanRequest {
    static let key: UInt64 = 780433323971533884
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.functionCount))
        words.append(UInt64(self.entryIndex))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InterpreterGraphResult {
        InterpreterGraphResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct EntryPointSelectionInput: Equatable {
    let bytes: [UInt8]
    let hasExplicit: UInt64
    let candidateCount: UInt64
}
struct EntryPointSelectionResult: Equatable {
    let words: [UInt64]
}
extension EntryPointSelectionInput: LeanScanRequest {
    static let key: UInt64 = 16717103165025579330
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.hasExplicit))
        words.append(UInt64(self.candidateCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> EntryPointSelectionResult {
        EntryPointSelectionResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct IntroducedAtVersionInput: Equatable {
    let bytes: [UInt8]
    let leftLength: UInt64
}
struct IntroducedAtVersionResult: Equatable {
    let words: [UInt64]
}
extension IntroducedAtVersionInput: LeanScanRequest {
    static let key: UInt64 = 13349461975393858628
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.leftLength))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> IntroducedAtVersionResult {
        IntroducedAtVersionResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct PluginOptionsInput: Equatable {
    let bytes: [UInt8]
}
struct PluginOptionsResult: Equatable {
    let words: [UInt64]
}
extension PluginOptionsInput: LeanScanRequest {
    static let key: UInt64 = 18186418062207522707
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> PluginOptionsResult {
        PluginOptionsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LombokPropertySelectionInput: Equatable {
    let bytes: [UInt8]
}
struct LombokPropertySelectionResult: Equatable {
    let words: [UInt64]
}
extension LombokPropertySelectionInput: LeanScanRequest {
    static let key: UInt64 = 10552698999520536290
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LombokPropertySelectionResult {
        LombokPropertySelectionResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct FingerprintIDNormalizationInput: Equatable {
    let bytes: [UInt8]
    let exprCount: UInt64
    let labelCount: UInt64
}
struct FingerprintIDNormalizationResult: Equatable {
    let words: [UInt64]
}
extension FingerprintIDNormalizationInput: LeanScanRequest {
    static let key: UInt64 = 9165971876522533824
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.exprCount))
        words.append(UInt64(self.labelCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FingerprintIDNormalizationResult {
        FingerprintIDNormalizationResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct AnnotationMemberTypeInput: Equatable {
    let bytes: [UInt8]
    let nodeCount: UInt64
}
struct AnnotationMemberTypeResult: Equatable {
    let words: [UInt64]
}
extension AnnotationMemberTypeInput: LeanScanRequest {
    static let key: UInt64 = 1166553164766236722
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.nodeCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> AnnotationMemberTypeResult {
        AnnotationMemberTypeResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ReflectionMetadataSerializationInput: Equatable {
    let bytes: [UInt8]
    let recordCount: UInt64
}
struct ReflectionMetadataSerializationResult: Equatable {
    let words: [UInt64]
}
extension ReflectionMetadataSerializationInput: LeanScanRequest {
    static let key: UInt64 = 644319983633374454
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.recordCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ReflectionMetadataSerializationResult {
        ReflectionMetadataSerializationResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct AllOpenSelectionInput: Equatable {
    let bytes: [UInt8]
}
struct AllOpenSelectionResult: Equatable {
    let words: [UInt64]
}
extension AllOpenSelectionInput: LeanScanRequest {
    static let key: UInt64 = 10217733514112187720
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> AllOpenSelectionResult {
        AllOpenSelectionResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct LinkerArgumentTokenizeInput: Equatable {
    let bytes: [UInt8]
}
struct LinkerArgumentTokenizeResult: Equatable {
    let words: [UInt64]
}
extension LinkerArgumentTokenizeInput: LeanScanRequest {
    static let key: UInt64 = 16989377432427935423
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LinkerArgumentTokenizeResult {
        LinkerArgumentTokenizeResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct JVMInverseBranchInput: Equatable {
    let opcode: UInt8
}
struct JVMInverseBranchResult: Equatable {
    let inverse: UInt8
}
struct AnonymousFunctionStartInput: Equatable {
    let tokens: [UInt64]
}
struct AnonymousFunctionStartResult: Equatable {
    let accepted: Bool
}
extension AnonymousFunctionStartInput: LeanScanRequest {
    static let key: UInt64 = 1895075383454800444
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> AnonymousFunctionStartResult {
        AnonymousFunctionStartResult(accepted: words[start + 0] == 1)
    }
}
struct BlockCommentScanInput: Equatable {
    let bytes: [UInt8]
}
struct BlockCommentScanResult: Equatable {
    let terminated: Bool
    let consumed: UInt64
}
extension BlockCommentScanInput: LeanScanRequest {
    static let key: UInt64 = 2955394942127453546
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> BlockCommentScanResult {
        BlockCommentScanResult(terminated: words[start + 0] == 1, consumed: words[start + 1])
    }
}
struct CRC32Input: Equatable {
    let bytes: [UInt8]
    let checksum: UInt32
}
struct CRC32Result: Equatable {
    let checksum: UInt64
}
extension CRC32Input: LeanScanRequest {
    static let key: UInt64 = 6744305272216236012
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.checksum))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> CRC32Result {
        CRC32Result(checksum: words[start + 0])
    }
}
struct CatchParameterInput: Equatable {
    let tokens: [UInt64]
    let annotationWidth: UInt64
    let typeWidth: UInt64
    let typeSuccess: UInt64
}
struct CatchParameterResult: Equatable {
    let hasOpenParen: Bool
    let namePresent: Bool
    let colonPresent: Bool
    let diagDeclare: Bool
    let diagExpectColon: Bool
    let diagExpectType: Bool
    let diagExpectClose: Bool
    let consumed: UInt64
}
extension CatchParameterInput: LeanScanRequest {
    static let key: UInt64 = 5884842517625818279
    static let outputWidth = 8
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        words.append(UInt64(self.annotationWidth))
        words.append(UInt64(self.typeWidth))
        words.append(UInt64(self.typeSuccess))
        return words
    }
    static var fixedOutputWidth: Int { 8 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> CatchParameterResult {
        CatchParameterResult(hasOpenParen: words[start + 0] == 1, namePresent: words[start + 1] == 1, colonPresent: words[start + 2] == 1, diagDeclare: words[start + 3] == 1, diagExpectColon: words[start + 4] == 1, diagExpectType: words[start + 5] == 1, diagExpectClose: words[start + 6] == 1, consumed: words[start + 7])
    }
}
struct ContinuationBoundaryInput: Equatable {
    let prevClasses: [UInt64]
    let nextFirst: UInt64
    let nextSecond: UInt64
    let oracle: UInt64
}
struct ContinuationBoundaryResult: Equatable {
    let decision: Bool
}
extension ContinuationBoundaryInput: LeanScanRequest {
    static let key: UInt64 = 8027504259269846367
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(prevClasses.count)]
        words.append(contentsOf: self.prevClasses)
        words.append(UInt64(self.nextFirst))
        words.append(UInt64(self.nextSecond))
        words.append(UInt64(self.oracle))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ContinuationBoundaryResult {
        ContinuationBoundaryResult(decision: words[start + 0] == 1)
    }
}
struct DoBodyScanInput: Equatable {
    let tokens: [UInt64]
}
struct DoBodyScanResult: Equatable {
    let consumed: UInt64
}
extension DoBodyScanInput: LeanScanRequest {
    static let key: UInt64 = 10114066583875911189
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DoBodyScanResult {
        DoBodyScanResult(consumed: words[start + 0])
    }
}
struct ExplicitTypeArgsScanInput: Equatable {
    let tokens: [UInt64]
}
struct ExplicitTypeArgsScanResult: Equatable {
    let status: UInt64
    let consumed: UInt64
    let positions: [UInt64]
}
extension ExplicitTypeArgsScanInput: LeanScanRequest {
    static let key: UInt64 = 12242028661670786765
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ExplicitTypeArgsScanResult {
        ExplicitTypeArgsScanResult(status: words[start + 0], consumed: words[start + 1], positions: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct ForHeaderBoundaryInput: Equatable {
    let tokens: [UInt64]
}
struct ForHeaderBoundaryResult: Equatable {
    let stopCode: UInt64
    let stopOffset: UInt64
    let commas: [UInt64]
}
extension ForHeaderBoundaryInput: LeanScanRequest {
    static let key: UInt64 = 4653884612121239021
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ForHeaderBoundaryResult {
        ForHeaderBoundaryResult(stopCode: words[start + 0], stopOffset: words[start + 1], commas: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct FunctionTypeCallableReceiverInput: Equatable {
    let tokens: [UInt64]
}
struct FunctionTypeCallableReceiverResult: Equatable {
    let matched: Bool
    let closeIndex: UInt64
}
extension FunctionTypeCallableReceiverInput: LeanScanRequest {
    static let key: UInt64 = 14177750914958309874
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FunctionTypeCallableReceiverResult {
        FunctionTypeCallableReceiverResult(matched: words[start + 0] == 1, closeIndex: words[start + 1])
    }
}
struct InnermostExprInput: Equatable {
    let entries: [UInt64]
    let offset: UInt64
}
struct InnermostExprResult: Equatable {
    let status: UInt64
    let exprID: UInt64
}
extension InnermostExprInput: LeanScanRequest {
    static let key: UInt64 = 1555798876263869849
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(entries.count)]
        words.append(contentsOf: self.entries)
        words.append(UInt64(self.offset))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InnermostExprResult {
        InnermostExprResult(status: words[start + 0], exprID: words[start + 1])
    }
}
struct JSONRPCFrameInput: Equatable {
    let bytes: [UInt8]
    let maxBody: UInt64
    let maxHeader: UInt64
}
struct JSONRPCFrameResult: Equatable {
    let action: UInt64
    let first: UInt64
    let second: UInt64
    let third: UInt64
}
extension JSONRPCFrameInput: LeanScanRequest {
    static let key: UInt64 = 17526751765135361781
    static let outputWidth = 4
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.maxBody))
        words.append(UInt64(self.maxHeader))
        return words
    }
    static var fixedOutputWidth: Int { 4 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> JSONRPCFrameResult {
        JSONRPCFrameResult(action: words[start + 0], first: words[start + 1], second: words[start + 2], third: words[start + 3])
    }
}
struct JavaPropertiesInput: Equatable {
    let units: [UInt64]
}
struct JavaPropertiesResult: Equatable {
    let words: [UInt64]
}
extension JavaPropertiesInput: LeanScanRequest {
    static let key: UInt64 = 7459984761685964769
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(units.count)]
        words.append(contentsOf: self.units)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> JavaPropertiesResult {
        JavaPropertiesResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibCompatibilityInput: Equatable {
    let words: [UInt64]
}
struct KlibCompatibilityResult: Equatable {
    let status: UInt64
    let reason: UInt64
}
extension KlibCompatibilityInput: LeanScanRequest {
    static let key: UInt64 = 14608468946234447958
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibCompatibilityResult {
        KlibCompatibilityResult(status: words[start + 0], reason: words[start + 1])
    }
}
struct KlibFunctionTypeShapeInput: Equatable {
    let units: [UInt64]
}
struct KlibFunctionTypeShapeResult: Equatable {
    let status: UInt64
    let arity: UInt64
    let isSuspend: UInt64
}
extension KlibFunctionTypeShapeInput: LeanScanRequest {
    static let key: UInt64 = 7954474842283596035
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(units.count)]
        words.append(contentsOf: self.units)
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibFunctionTypeShapeResult {
        KlibFunctionTypeShapeResult(status: words[start + 0], arity: words[start + 1], isSuspend: words[start + 2])
    }
}
struct KlibWobblyTF8Input: Equatable {
    let bytes: [UInt64]
}
struct KlibWobblyTF8Result: Equatable {
    let status: UInt64
    let units: [UInt64]
}
extension KlibWobblyTF8Input: LeanScanRequest {
    static let key: UInt64 = 7495898853030068315
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        words.append(contentsOf: self.bytes)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibWobblyTF8Result {
        KlibWobblyTF8Result(status: words[start + 0], units: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct LSPEditRangeConstInput: Equatable {
    let words: [UInt64]
}
struct LSPEditRangeConstResult: Equatable {
    let status: UInt64
    let first: UInt64
    let second: UInt64
}
extension LSPEditRangeConstInput: LeanScanRequest {
    static let key: UInt64 = 14069052550029808533
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LSPEditRangeConstResult {
        LSPEditRangeConstResult(status: words[start + 0], first: words[start + 1], second: words[start + 2])
    }
}
struct LSPEditRangeOverrideInput: Equatable {
    let words: [UInt64]
}
struct LSPEditRangeOverrideResult: Equatable {
    let status: UInt64
    let pos: UInt64
}
extension LSPEditRangeOverrideInput: LeanScanRequest {
    static let key: UInt64 = 1964331844474156620
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LSPEditRangeOverrideResult {
        LSPEditRangeOverrideResult(status: words[start + 0], pos: words[start + 1])
    }
}
struct LayoutKeySlotsInput: Equatable {
    let bytes: [UInt8]
    let separator: UInt64
}
struct LayoutKeySlotsResult: Equatable {
    let words: [UInt64]
}
extension LayoutKeySlotsInput: LeanScanRequest {
    static let key: UInt64 = 341371741530639762
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.separator))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LayoutKeySlotsResult {
        LayoutKeySlotsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ManifestWrapInput: Equatable {
    let bytes: [UInt64]
    let hasMain: UInt64
}
struct ManifestWrapResult: Equatable {
    let manifest: [UInt64]
}
extension ManifestWrapInput: LeanScanRequest {
    static let key: UInt64 = 5040675871388700524
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        words.append(contentsOf: self.bytes)
        words.append(UInt64(self.hasMain))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ManifestWrapResult {
        ManifestWrapResult(manifest: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct PostfixDispatchInput: Equatable {
    let current: UInt64
    let next: UInt64
    let third: UInt64
}
struct PostfixDispatchResult: Equatable {
    let action: UInt64
    let suffixStart: UInt64
}
extension PostfixDispatchInput: LeanWordRequest {
    static let key: UInt64 = 4525367945330180129
    static let inputWidth = 3
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.current)
        words[start + 1] = UInt64(self.next)
        words[start + 2] = UInt64(self.third)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> PostfixDispatchResult {
        PostfixDispatchResult(action: words[start + 0], suffixStart: words[start + 1])
    }
}
struct PrefixUnaryDispatchInput: Equatable {
    let current: UInt64
    let next: UInt64
}
struct PrefixUnaryDispatchResult: Equatable {
    let action: UInt64
}
extension PrefixUnaryDispatchInput: LeanWordRequest {
    static let key: UInt64 = 12134759912211725400
    static let inputWidth = 2
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.current)
        words[start + 1] = UInt64(self.next)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> PrefixUnaryDispatchResult {
        PrefixUnaryDispatchResult(action: words[start + 0])
    }
}
struct ProtoFieldsInput: Equatable {
    let bytes: [UInt8]
}
struct ProtoFieldsResult: Equatable {
    let words: [UInt64]
}
extension ProtoFieldsInput: LeanScanRequest {
    static let key: UInt64 = 3292694370595107726
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ProtoFieldsResult {
        ProtoFieldsResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct RawStringQuoteRunInput: Equatable {
    let length: UInt64
}
struct RawStringQuoteRunResult: Equatable {
    let bodyEnd: UInt64
}
extension RawStringQuoteRunInput: LeanWordRequest {
    static let key: UInt64 = 8008259891665985044
    static let inputWidth = 1
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.length)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> RawStringQuoteRunResult {
        RawStringQuoteRunResult(bodyEnd: words[start + 0])
    }
}
struct SerializerMaskInput: Equatable {
    let flags: [UInt64]
}
struct SerializerMaskResult: Equatable {
    let allMask: UInt64
    let optionalMask: UInt64
    let requiredMask: UInt64
}
extension SerializerMaskInput: LeanScanRequest {
    static let key: UInt64 = 15029622875119945515
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(flags.count)]
        words.append(contentsOf: self.flags)
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SerializerMaskResult {
        SerializerMaskResult(allMask: words[start + 0], optionalMask: words[start + 1], requiredMask: words[start + 2])
    }
}
struct StatementKindInput: Equatable {
    let children: [UInt64]
    let leadClass: UInt64
}
struct StatementKindResult: Equatable {
    let encoded: UInt64
}
extension StatementKindInput: LeanScanRequest {
    static let key: UInt64 = 3599184528723130398
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(children.count)]
        words.append(contentsOf: self.children)
        words.append(UInt64(self.leadClass))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StatementKindResult {
        StatementKindResult(encoded: words[start + 0])
    }
}
struct StatementRangesInput: Equatable {
    let tokens: [UInt64]
}
struct StatementRangesResult: Equatable {
    let ranges: [UInt64]
}
extension StatementRangesInput: LeanScanRequest {
    static let key: UInt64 = 16044527581573763000
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StatementRangesResult {
        StatementRangesResult(ranges: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct StringBodyScanInput: Equatable {
    let bytes: [UInt64]
}
struct StringBodyScanResult: Equatable {
    let terminated: Bool
    let consumed: UInt64
    let events: [UInt64]
}
extension StringBodyScanInput: LeanScanRequest {
    static let key: UInt64 = 16461947436670302454
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        words.append(contentsOf: self.bytes)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StringBodyScanResult {
        StringBodyScanResult(terminated: words[start + 0] == 1, consumed: words[start + 1], events: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct TailScanInput: Equatable {
    let mode: UInt64
    let tokenBits: UInt64
    let nextTokenBits: UInt64
    let stateBits: UInt64
    let oracleBits: UInt64
}
struct TailScanResult: Equatable {
    let encoded: UInt64
}
extension TailScanInput: LeanWordRequest {
    static let key: UInt64 = 17182349986404703039
    static let inputWidth = 5
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.mode)
        words[start + 1] = UInt64(self.tokenBits)
        words[start + 2] = UInt64(self.nextTokenBits)
        words[start + 3] = UInt64(self.stateBits)
        words[start + 4] = UInt64(self.oracleBits)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> TailScanResult {
        TailScanResult(encoded: words[start + 0])
    }
}
struct TemplateScanInput: Equatable {
    let bytes: [UInt8]
    let pos: UInt64
    let depth: UInt64
}
struct TemplateScanResult: Equatable {
    let stopReason: UInt64
    let depthAtStop: UInt64
    let events: [UInt64]
}
extension TemplateScanInput: LeanScanRequest {
    static let key: UInt64 = 8680750743435145680
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        words.append(UInt64(self.pos))
        words.append(UInt64(self.depth))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TemplateScanResult {
        TemplateScanResult(stopReason: words[start + 0], depthAtStop: words[start + 1], events: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct TrailingLambdaAcceptanceInput: Equatable {
    let words: [UInt64]
}
struct TrailingLambdaAcceptanceResult: Equatable {
    let accept: UInt64
}
extension TrailingLambdaAcceptanceInput: LeanScanRequest {
    static let key: UInt64 = 15497111474930731852
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TrailingLambdaAcceptanceResult {
        TrailingLambdaAcceptanceResult(accept: words[start + 0])
    }
}
struct TryHandlerDecisionInput: Equatable {
    let current: UInt64
    let next: UInt64
}
struct TryHandlerDecisionResult: Equatable {
    let isHandlerKeyword: UInt64
    let accepts: UInt64
}
extension TryHandlerDecisionInput: LeanWordRequest {
    static let key: UInt64 = 9804668784315260291
    static let inputWidth = 2
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.current)
        words[start + 1] = UInt64(self.next)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> TryHandlerDecisionResult {
        TryHandlerDecisionResult(isHandlerKeyword: words[start + 0], accepts: words[start + 1])
    }
}
struct TypeArgumentsEndInput: Equatable {
    let tokens: [UInt64]
    let startPos: UInt64
}
struct TypeArgumentsEndResult: Equatable {
    let endIndex: UInt64
}
extension TypeArgumentsEndInput: LeanScanRequest {
    static let key: UInt64 = 762211780007632494
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(tokens.count)]
        words.append(contentsOf: self.tokens)
        words.append(UInt64(self.startPos))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TypeArgumentsEndResult {
        TypeArgumentsEndResult(endIndex: words[start + 0])
    }
}
struct UnclosedStatementDelimiterInput: Equatable {
    let words: [UInt64]
}
struct UnclosedStatementDelimiterResult: Equatable {
    let unclosed: UInt64
}
extension UnclosedStatementDelimiterInput: LeanScanRequest {
    static let key: UInt64 = 5048054804818543636
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> UnclosedStatementDelimiterResult {
        UnclosedStatementDelimiterResult(unclosed: words[start + 0])
    }
}
struct WhenBranchBodyEndInput: Equatable {
    let words: [UInt64]
}
struct WhenBranchBodyEndResult: Equatable {
    let endOffset: UInt64
}
extension WhenBranchBodyEndInput: LeanScanRequest {
    static let key: UInt64 = 14441710429805594704
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WhenBranchBodyEndResult {
        WhenBranchBodyEndResult(endOffset: words[start + 0])
    }
}
struct WhenBranchHeaderInput: Equatable {
    let words: [UInt64]
}
struct WhenBranchHeaderResult: Equatable {
    let accept: UInt64
}
extension WhenBranchHeaderInput: LeanScanRequest {
    static let key: UInt64 = 11817967067220597830
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WhenBranchHeaderResult {
        WhenBranchHeaderResult(accept: words[start + 0])
    }
}
struct XMLEntityInput: Equatable {
    let scalars: [UInt64]
    let start: UInt64
}
struct XMLEntityResult: Equatable {
    let status: UInt64
    let scalar: UInt64
    let next: UInt64
}
extension XMLEntityInput: LeanScanRequest {
    static let key: UInt64 = 16841777485051131175
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(scalars.count)]
        words.append(contentsOf: self.scalars)
        words.append(UInt64(self.start))
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> XMLEntityResult {
        XMLEntityResult(status: words[start + 0], scalar: words[start + 1], next: words[start + 2])
    }
}
struct ASTModifiersInput: Equatable {
    let words: [UInt64]
    let site: UInt64
}
struct ASTModifiersResult: Equatable {
    let status: UInt64
    let triples: [UInt64]
}
extension ASTModifiersInput: LeanScanRequest {
    static let key: UInt64 = 8678409372846283736
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.site))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ASTModifiersResult {
        ASTModifiersResult(status: words[start + 0], triples: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ConstructorDelegationInput: Equatable {
    let words: [UInt64]
    let hasPrimarySyntax: UInt64
    let hasSuperclass: UInt64
}
struct ConstructorDelegationResult: Equatable {
    let diagnostics: [UInt64]
}
extension ConstructorDelegationInput: LeanScanRequest {
    static let key: UInt64 = 4552872973132618392
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.hasPrimarySyntax))
        words.append(UInt64(self.hasSuperclass))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ConstructorDelegationResult {
        ConstructorDelegationResult(diagnostics: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct DeflateHuffmanInput: Equatable {
    let words: [UInt64]
}
struct DeflateHuffmanResult: Equatable {
    let cells: [UInt64]
}
extension DeflateHuffmanInput: LeanScanRequest {
    static let key: UInt64 = 17721092747583225449
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DeflateHuffmanResult {
        DeflateHuffmanResult(cells: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct ExternalCalleeEntryKeyInput: Equatable {
    let rawKey: UInt64
    let canonicalStringLengthKey: UInt64
    let kind: UInt64
    let argumentCount: UInt64
}
struct ExternalCalleeEntryKeyResult: Equatable {
    let key: UInt64
}
extension ExternalCalleeEntryKeyInput: LeanWordRequest {
    static let key: UInt64 = 8877210739550935899
    static let inputWidth = 4
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.rawKey)
        words[start + 1] = UInt64(self.canonicalStringLengthKey)
        words[start + 2] = UInt64(self.kind)
        words[start + 3] = UInt64(self.argumentCount)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ExternalCalleeEntryKeyResult {
        ExternalCalleeEntryKeyResult(key: words[start + 0])
    }
}
struct FinallyCleanupPlanInput: Equatable {
    let words: [UInt64]
}
struct FinallyCleanupPlanResult: Equatable {
    let valid: UInt64
    let plan: [UInt64]
}
extension FinallyCleanupPlanInput: LeanScanRequest {
    static let key: UInt64 = 13659040178295282960
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> FinallyCleanupPlanResult {
        FinallyCleanupPlanResult(valid: words[start + 0], plan: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct InterfaceMethodSelectionInput: Equatable {
    let words: [UInt64]
}
struct InterfaceMethodSelectionResult: Equatable {
    let valid: UInt64
    let selection: [UInt64]
}
extension InterfaceMethodSelectionInput: LeanScanRequest {
    static let key: UInt64 = 10973153775660692599
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InterfaceMethodSelectionResult {
        InterfaceMethodSelectionResult(valid: words[start + 0], selection: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct SignatureVariancePrefixInput: Equatable {
    let kind: UInt64
    let declVariance: UInt64
    let parameterPosition: UInt64
    let suppressed: UInt64
}
struct SignatureVariancePrefixResult: Equatable {
    let code: UInt64
}
extension SignatureVariancePrefixInput: LeanWordRequest {
    static let key: UInt64 = 8640726525905042594
    static let inputWidth = 4
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.kind)
        words[start + 1] = UInt64(self.declVariance)
        words[start + 2] = UInt64(self.parameterPosition)
        words[start + 3] = UInt64(self.suppressed)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> SignatureVariancePrefixResult {
        SignatureVariancePrefixResult(code: words[start + 0])
    }
}
struct BlockNormalizationInput: Equatable {
    let words: [UInt64]
}
struct BlockNormalizationResult: Equatable {
    let valid: UInt64
    let entries: [UInt64]
}
extension BlockNormalizationInput: LeanScanRequest {
    static let key: UInt64 = 2309078424500592945
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> BlockNormalizationResult {
        BlockNormalizationResult(valid: words[start + 0], entries: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct JVMNameHashInput: Equatable {
    let words: [UInt64]
}
struct JVMNameHashResult: Equatable {
    let valid: UInt64
    let bytes: [UInt64]
}
extension JVMNameHashInput: LeanScanRequest {
    static let key: UInt64 = 6910070989278069954
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> JVMNameHashResult {
        JVMNameHashResult(valid: words[start + 0], bytes: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct CompactMetadataIndexInput: Equatable {
    let words: [UInt64]
}
struct CompactMetadataIndexResult: Equatable {
    let valid: UInt64
    let recordCount: UInt64
    let stringCount: UInt64
    let tableStart: UInt64
    let bodyStart: UInt64
    let stringRanges: [UInt64]
}
extension CompactMetadataIndexInput: LeanScanRequest {
    static let key: UInt64 = 359321644107398311
    static let outputWidth = 6
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 5 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> CompactMetadataIndexResult {
        CompactMetadataIndexResult(valid: words[start + 0], recordCount: words[start + 1], stringCount: words[start + 2], tableStart: words[start + 3], bodyStart: words[start + 4], stringRanges: (0 ..< max(0, written - 5)).map { words[start + 5 + $0] })
    }
}
struct InlineExprAliasResolutionInput: Equatable {
    let words: [UInt64]
}
struct InlineExprAliasResolutionResult: Equatable {
    let valid: UInt64
    let resolved: UInt64
}
extension InlineExprAliasResolutionInput: LeanScanRequest {
    static let key: UInt64 = 2128449315747221573
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineExprAliasResolutionResult {
        InlineExprAliasResolutionResult(valid: words[start + 0], resolved: words[start + 1])
    }
}
struct WasmTableSlotsInput: Equatable {
    let words: [UInt64]
}
struct WasmTableSlotsResult: Equatable {
    let valid: UInt64
    let slot: UInt64
    let tableCount: UInt64
    let table: [UInt64]
}
extension WasmTableSlotsInput: LeanScanRequest {
    static let key: UInt64 = 1843935932167900146
    static let outputWidth = 4
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WasmTableSlotsResult {
        WasmTableSlotsResult(valid: words[start + 0], slot: words[start + 1], tableCount: words[start + 2], table: (0 ..< max(0, written - 3)).map { words[start + 3 + $0] })
    }
}
struct WasmLocalSlotsInput: Equatable {
    let words: [UInt64]
}
struct WasmLocalSlotsResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension WasmLocalSlotsInput: LeanScanRequest {
    static let key: UInt64 = 12656731002211670523
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WasmLocalSlotsResult {
        WasmLocalSlotsResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct NativeNameManglingInput: Equatable {
    let words: [UInt64]
}
struct NativeNameManglingResult: Equatable {
    let valid: UInt64
    let bytes: [UInt64]
}
extension NativeNameManglingInput: LeanScanRequest {
    static let key: UInt64 = 4706188780455207040
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> NativeNameManglingResult {
        NativeNameManglingResult(valid: words[start + 0], bytes: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct LinkerForceLoadPlanInput: Equatable {
    let words: [UInt64]
}
struct LinkerForceLoadPlanResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension LinkerForceLoadPlanInput: LeanScanRequest {
    static let key: UInt64 = 102972488926041639
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LinkerForceLoadPlanResult {
        LinkerForceLoadPlanResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct InlineRecursiveCalleesInput: Equatable {
    let words: [UInt64]
}
struct InlineRecursiveCalleesResult: Equatable {
    let valid: UInt64
    let positions: [UInt64]
}
extension InlineRecursiveCalleesInput: LeanScanRequest {
    static let key: UInt64 = 4205348396761865519
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineRecursiveCalleesResult {
        InlineRecursiveCalleesResult(valid: words[start + 0], positions: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct InlineMandatoryExpansionInput: Equatable {
    let hasKnown: UInt64
    let knownBodyless: UInt64
    let declaredExists: UInt64
    let declaredMatches: UInt64
    let externalMatches: UInt64
    let candidateCount: UInt64
    let uniqueCandidateBodyless: UInt64
}
struct InlineMandatoryExpansionResult: Equatable {
    let valid: UInt64
    let result: UInt64
}
extension InlineMandatoryExpansionInput: LeanWordRequest {
    static let key: UInt64 = 11149712947330518972
    static let inputWidth = 7
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.hasKnown)
        words[start + 1] = UInt64(self.knownBodyless)
        words[start + 2] = UInt64(self.declaredExists)
        words[start + 3] = UInt64(self.declaredMatches)
        words[start + 4] = UInt64(self.externalMatches)
        words[start + 5] = UInt64(self.candidateCount)
        words[start + 6] = UInt64(self.uniqueCandidateBodyless)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> InlineMandatoryExpansionResult {
        InlineMandatoryExpansionResult(valid: words[start + 0], result: words[start + 1])
    }
}
struct DeclarationReferenceEdgesInput: Equatable {
    let words: [UInt64]
}
struct DeclarationReferenceEdgesResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension DeclarationReferenceEdgesInput: LeanScanRequest {
    static let key: UInt64 = 415089839061388094
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DeclarationReferenceEdgesResult {
        DeclarationReferenceEdgesResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ConstraintBoundInsertInput: Equatable {
    let words: [UInt64]
}
struct ConstraintBoundInsertResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension ConstraintBoundInsertInput: LeanScanRequest {
    static let key: UInt64 = 17007104556631629164
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ConstraintBoundInsertResult {
        ConstraintBoundInsertResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct StdlibPackageInclusionInput: Equatable {
    let words: [UInt64]
}
struct StdlibPackageInclusionResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension StdlibPackageInclusionInput: LeanScanRequest {
    static let key: UInt64 = 1832968487685592976
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StdlibPackageInclusionResult {
        StdlibPackageInclusionResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct AndroidSDKVersionInput: Equatable {
    let words: [UInt64]
}
struct AndroidSDKVersionResult: Equatable {
    let valid: UInt64
    let result: UInt64
}
extension AndroidSDKVersionInput: LeanScanRequest {
    static let key: UInt64 = 1858352299269785161
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> AndroidSDKVersionResult {
        AndroidSDKVersionResult(valid: words[start + 0], result: words[start + 1])
    }
}
struct DeclarationInvalidationInput: Equatable {
    let words: [UInt64]
}
struct DeclarationInvalidationResult: Equatable {
    let valid: UInt64
    let invalidated: [UInt64]
}
extension DeclarationInvalidationInput: LeanScanRequest {
    static let key: UInt64 = 7802773605249179243
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DeclarationInvalidationResult {
        DeclarationInvalidationResult(valid: words[start + 0], invalidated: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct TopLevelFunctionReachabilityInput: Equatable {
    let words: [UInt64]
}
struct TopLevelFunctionReachabilityResult: Equatable {
    let valid: UInt64
    let omitted: [UInt64]
}
extension TopLevelFunctionReachabilityInput: LeanScanRequest {
    static let key: UInt64 = 7031059537693326217
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TopLevelFunctionReachabilityResult {
        TopLevelFunctionReachabilityResult(valid: words[start + 0], omitted: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ObjectLiteralMemberRangesInput: Equatable {
    let words: [UInt64]
}
struct ObjectLiteralMemberRangesResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension ObjectLiteralMemberRangesInput: LeanScanRequest {
    static let key: UInt64 = 5464024260909270776
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ObjectLiteralMemberRangesResult {
        ObjectLiteralMemberRangesResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct MavenVersionInput: Equatable {
    let words: [UInt64]
}
struct MavenVersionResult: Equatable {
    let valid: UInt64
    let comparison: UInt64
}
extension MavenVersionInput: LeanScanRequest {
    static let key: UInt64 = 5112877521900493535
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MavenVersionResult {
        MavenVersionResult(valid: words[start + 0], comparison: words[start + 1])
    }
}
struct DependencyRecompilationInput: Equatable {
    let words: [UInt64]
}
struct DependencyRecompilationResult: Equatable {
    let valid: UInt64
    let positions: [UInt64]
}
extension DependencyRecompilationInput: LeanScanRequest {
    static let key: UInt64 = 4607129726810301526
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> DependencyRecompilationResult {
        DependencyRecompilationResult(valid: words[start + 0], positions: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct KlibLambdaCapturesInput: Equatable {
    let words: [UInt64]
}
struct KlibLambdaCapturesResult: Equatable {
    let valid: UInt64
    let captures: [UInt64]
}
extension KlibLambdaCapturesInput: LeanScanRequest {
    static let key: UInt64 = 2300461052575745994
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibLambdaCapturesResult {
        KlibLambdaCapturesResult(valid: words[start + 0], captures: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct MavenManagedVersionsInput: Equatable {
    let words: [UInt64]
}
struct MavenManagedVersionsResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension MavenManagedVersionsInput: LeanScanRequest {
    static let key: UInt64 = 11067534317031236700
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MavenManagedVersionsResult {
        MavenManagedVersionsResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct MavenPOMExpansionInput: Equatable {
    let words: [UInt64]
}
struct MavenPOMExpansionResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension MavenPOMExpansionInput: LeanScanRequest {
    static let key: UInt64 = 12910305719884424645
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MavenPOMExpansionResult {
        MavenPOMExpansionResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct MavenRequestsInput: Equatable {
    let words: [UInt64]
}
struct MavenRequestsResult: Equatable {
    let valid: UInt64
    let position: UInt64
}
extension MavenRequestsInput: LeanScanRequest {
    static let key: UInt64 = 12746343681178315752
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> MavenRequestsResult {
        MavenRequestsResult(valid: words[start + 0], position: words[start + 1])
    }
}
struct VirtualCallPlanInput: Equatable {
    let words: [UInt64]
}
struct VirtualCallPlanResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension VirtualCallPlanInput: LeanScanRequest {
    static let key: UInt64 = 7754305492109232277
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> VirtualCallPlanResult {
        VirtualCallPlanResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct KIRReadInputInput: Equatable {
    let words: [UInt64]
}
struct KIRReadInputResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension KIRReadInputInput: LeanScanRequest {
    static let key: UInt64 = 11115542005711525382
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KIRReadInputResult {
        KIRReadInputResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct ExternalPhysicalSignatureInput: Equatable {
    let words: [UInt64]
}
struct ExternalPhysicalSignatureResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension ExternalPhysicalSignatureInput: LeanScanRequest {
    static let key: UInt64 = 480397971195134358
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> ExternalPhysicalSignatureResult {
        ExternalPhysicalSignatureResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct InlineLabelRelocationInput: Equatable {
    let words: [UInt64]
}
struct InlineLabelRelocationResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension InlineLabelRelocationInput: LeanScanRequest {
    static let key: UInt64 = 17569341607533152484
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> InlineLabelRelocationResult {
        InlineLabelRelocationResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct SignatureClassRefsInput: Equatable {
    let words: [UInt64]
}
struct SignatureClassRefsResult: Equatable {
    let valid: UInt64
    let output: [UInt64]
}
extension SignatureClassRefsInput: LeanScanRequest {
    static let key: UInt64 = 3622340320897020544
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SignatureClassRefsResult {
        SignatureClassRefsResult(valid: words[start + 0], output: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct GCRootFramePlanInput: Equatable {
    let words: [UInt64]
    let parameterCount: UInt64
    let expressionCount: UInt64
}
struct GCRootFramePlanResult: Equatable {
    let assignments: [UInt64]
}
extension GCRootFramePlanInput: LeanScanRequest {
    static let key: UInt64 = 12995246945659156292
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.parameterCount))
        words.append(UInt64(self.expressionCount))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> GCRootFramePlanResult {
        GCRootFramePlanResult(assignments: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibDynamicCodeLengthsInput: Equatable {
    let target: UInt64
    let position: UInt64
    let previous: UInt64
    let symbol: UInt64
    let extra: UInt64
}
struct KlibDynamicCodeLengthsResult: Equatable {
    let output: [UInt64]
}
extension KlibDynamicCodeLengthsInput: LeanScanRequest {
    static let key: UInt64 = 12625166570871188339
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = []
        words.append(UInt64(self.target))
        words.append(UInt64(self.position))
        words.append(UInt64(self.previous))
        words.append(UInt64(self.symbol))
        words.append(UInt64(self.extra))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibDynamicCodeLengthsResult {
        KlibDynamicCodeLengthsResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibOverlapCopyInput: Equatable {
    let words: [UInt64]
    let length: UInt64
    let distance: UInt64
    let outputLimit: UInt64
}
struct KlibOverlapCopyResult: Equatable {
    let output: [UInt64]
}
extension KlibOverlapCopyInput: LeanScanRequest {
    static let key: UInt64 = 17969168639729177503
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.length))
        words.append(UInt64(self.distance))
        words.append(UInt64(self.outputLimit))
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KlibOverlapCopyResult {
        KlibOverlapCopyResult(output: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct KlibStoredBlockInput: Equatable {
    let bitCount: UInt64
    let index: UInt64
    let inputCount: UInt64
    let outputRemaining: UInt64
    let lenLo: UInt64
    let lenHi: UInt64
    let nlenLo: UInt64
    let nlenHi: UInt64
}
struct KlibStoredBlockResult: Equatable {
    let status: UInt64
    let alignedPosition: UInt64
    let length: UInt64
    let copyStart: UInt64
    let copyEnd: UInt64
    let nextPosition: UInt64
}
extension KlibStoredBlockInput: LeanWordRequest {
    static let key: UInt64 = 11550580916147375984
    static let inputWidth = 8
    static let outputWidth = 6
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.bitCount)
        words[start + 1] = UInt64(self.index)
        words[start + 2] = UInt64(self.inputCount)
        words[start + 3] = UInt64(self.outputRemaining)
        words[start + 4] = UInt64(self.lenLo)
        words[start + 5] = UInt64(self.lenHi)
        words[start + 6] = UInt64(self.nlenLo)
        words[start + 7] = UInt64(self.nlenHi)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> KlibStoredBlockResult {
        KlibStoredBlockResult(status: words[start + 0], alignedPosition: words[start + 1], length: words[start + 2], copyStart: words[start + 3], copyEnd: words[start + 4], nextPosition: words[start + 5])
    }
}
struct KotlinMetadataInput: Equatable {
    let words: [UInt64]
    let firstChunkNonempty: UInt64
    let limit: UInt64
}
struct KotlinMetadataResult: Equatable {
    let status: UInt64
    let bytes: [UInt64]
}
extension KotlinMetadataInput: LeanScanRequest {
    static let key: UInt64 = 1000026740586275028
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.firstChunkNonempty))
        words.append(UInt64(self.limit))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> KotlinMetadataResult {
        KotlinMetadataResult(status: words[start + 0], bytes: (0 ..< max(0, written - 1)).map { words[start + 1 + $0] })
    }
}
struct LocalDestructuringInput: Equatable {
    let words: [UInt64]
    let afterKeyword: UInt64
    let bareFullForm: UInt64
}
struct LocalDestructuringResult: Equatable {
    let status: UInt64
    let opening: UInt64
    let closing: UInt64
    let initializerStart: UInt64
    let entries: [UInt64]
}
extension LocalDestructuringInput: LeanScanRequest {
    static let key: UInt64 = 2679050050315756395
    static let outputWidth = 5
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.afterKeyword))
        words.append(UInt64(self.bareFullForm))
        return words
    }
    static var fixedOutputWidth: Int { 4 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> LocalDestructuringResult {
        LocalDestructuringResult(status: words[start + 0], opening: words[start + 1], closing: words[start + 2], initializerStart: words[start + 3], entries: (0 ..< max(0, written - 4)).map { words[start + 4 + $0] })
    }
}
struct RuntimeVariantInput: Equatable {
    let words: [UInt64]
}
struct RuntimeVariantResult: Equatable {
    let status: UInt64
    let position: UInt64
}
extension RuntimeVariantInput: LeanScanRequest {
    static let key: UInt64 = 17562269664671114564
    static let outputWidth = 2
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> RuntimeVariantResult {
        RuntimeVariantResult(status: words[start + 0], position: words[start + 1])
    }
}
struct SerializerPropertiesInput: Equatable {
    let words: [UInt64]
}
struct SerializerPropertiesResult: Equatable {
    let words: [UInt64]
}
extension SerializerPropertiesInput: LeanScanRequest {
    static let key: UInt64 = 11121491958982844806
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SerializerPropertiesResult {
        SerializerPropertiesResult(words: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct SourceLineStartsInput: Equatable {
    let bytes: [UInt8]
}
struct SourceLineStartsResult: Equatable {
    let starts: [UInt64]
}
extension SourceLineStartsInput: LeanScanRequest {
    static let key: UInt64 = 6777414324960773492
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(bytes.count)]
        var index = 0
        while index < bytes.count {
            var word: UInt64 = 0
            var shift: UInt64 = 0
            while index < bytes.count, shift < 64 {
                word |= UInt64(bytes[index]) << shift
                index += 1
                shift += 8
            }
            words.append(word)
        }
        return words
    }
    static var fixedOutputWidth: Int { 0 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> SourceLineStartsResult {
        SourceLineStartsResult(starts: (0 ..< max(0, written - 0)).map { words[start + 0 + $0] })
    }
}
struct StdlibTemplateInput: Equatable {
    let words: [UInt64]
}
struct StdlibTemplateResult: Equatable {
    let status: UInt64
    let line: UInt64
    let reason: UInt64
    let triples: [UInt64]
}
extension StdlibTemplateInput: LeanScanRequest {
    static let key: UInt64 = 2755719116915017874
    static let outputWidth = 4
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        return words
    }
    static var fixedOutputWidth: Int { 3 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> StdlibTemplateResult {
        StdlibTemplateResult(status: words[start + 0], line: words[start + 1], reason: words[start + 2], triples: (0 ..< max(0, written - 3)).map { words[start + 3 + $0] })
    }
}
struct TestInheritanceInput: Equatable {
    let methods: [UInt64]
    let declNameId: UInt64
    let declOverride: UInt64
    let declParamsEmpty: UInt64
    let declReceiverNil: UInt64
    let declContextEmpty: UInt64
    let declTags: UInt64
    let testBit: UInt64
    let ignoreBit: UInt64
    let lifecycleMask: UInt64
}
struct TestInheritanceResult: Equatable {
    let kept: UInt64
    let annotations: UInt64
    let removeIds: [UInt64]
}
extension TestInheritanceInput: LeanScanRequest {
    static let key: UInt64 = 12345701366637135790
    static let outputWidth = 3
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(methods.count)]
        words.append(contentsOf: self.methods)
        words.append(UInt64(self.declNameId))
        words.append(UInt64(self.declOverride))
        words.append(UInt64(self.declParamsEmpty))
        words.append(UInt64(self.declReceiverNil))
        words.append(UInt64(self.declContextEmpty))
        words.append(UInt64(self.declTags))
        words.append(UInt64(self.testBit))
        words.append(UInt64(self.ignoreBit))
        words.append(UInt64(self.lifecycleMask))
        return words
    }
    static var fixedOutputWidth: Int { 2 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> TestInheritanceResult {
        TestInheritanceResult(kept: words[start + 0], annotations: words[start + 1], removeIds: (0 ..< max(0, written - 2)).map { words[start + 2 + $0] })
    }
}
struct WhenCoverageInput: Equatable {
    let words: [UInt64]
    let hasElse: UInt64
}
struct WhenCoverageResult: Equatable {
    let exhaustive: UInt64
}
extension WhenCoverageInput: LeanScanRequest {
    static let key: UInt64 = 17660082056971984107
    static let outputWidth = 1
    func encodeWords() -> [UInt64] {
        var words: [UInt64] = [UInt64(words.count)]
        words.append(contentsOf: self.words)
        words.append(UInt64(self.hasElse))
        return words
    }
    static var fixedOutputWidth: Int { 1 }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WhenCoverageResult {
        WhenCoverageResult(exhaustive: words[start + 0])
    }
}
struct CaptureVarianceScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_56628913fce86da9") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: CaptureVarianceInput) -> CaptureVarianceResult? {
        let raw = entry(row.outer, row.inner)
        guard raw != .max else { return nil }
        return CaptureVarianceResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct GlbDecisionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_f74c627c79b6e02c") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: GlbDecisionInput) -> GlbDecisionResult? {
        let raw = entry(row.isEmpty, row.allEqual, row.containsNothing, row.containsNullableNothing, row.nullableNothingSubsumesAll)
        guard raw != .max else { return nil }
        return GlbDecisionResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct LubNullabilityScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_8341ac612a0e6e62") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: LubNullabilityInput) -> LubNullabilityResult? {
        let raw = entry(row.anyMarked, row.anyCapable, row.baseCapable)
        guard raw != .max else { return nil }
        return LubNullabilityResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct NullabilitySubtypeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_a029d424e5b0ace3") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: NullabilitySubtypeInput) -> NullabilitySubtypeResult? {
        let raw = entry(row.lhs, row.rhs)
        guard raw != .max else { return nil }
        return NullabilitySubtypeResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct ProjectionSubtypeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_7a4d262cd1d9fdfa") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ProjectionSubtypeInput) -> ProjectionSubtypeResult? {
        let raw = entry(row.lhs, row.rhs, row.oracleForward, row.oracleBackward)
        guard raw != .max else { return nil }
        return ProjectionSubtypeResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct NominalAlignmentScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_7afc8381eecaab44") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: NominalAlignmentInput) -> NominalAlignmentResult? {
        let raw = entry(row.nullabilityOk, row.sameSymbol, row.reachable)
        guard raw != .max else { return nil }
        return NominalAlignmentResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct SafeMemberCallScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_0d76e5d8c4e6e7a9") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SafeMemberCallInput) -> SafeMemberCallResult? {
        let raw = entry(row.lateinitForm, row.scopeFunction, row.noArgs, row.constCallee, row.receiverNonNullable)
        guard raw != .max else { return nil }
        return SafeMemberCallResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct CoroutineResumePlanScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_73464cb425e5a7cf") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: CoroutineResumePlanInput) -> CoroutineResumePlanResult? {
        let raw = entry(row.isFirstBlock, row.hasTransition, row.hasThrownResultSlot, row.isMutexAcquisition, row.hasOverrideSlot, row.hasPlanSlot)
        guard raw != .max else { return nil }
        return CoroutineResumePlanResult(needsDispatcherEntry: UInt8(truncatingIfNeeded: raw), exceptionRoute: UInt8(truncatingIfNeeded: raw >> 8), skipCancellationCheck: UInt8(truncatingIfNeeded: raw >> 16), slotSource: UInt8(truncatingIfNeeded: raw >> 24))
    }
}
struct NullAssertPlanScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_4ec81eaaca971c84") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: NullAssertPlanInput) -> NullAssertPlanResult? {
        let raw = entry(row.probeCannotBeNull, row.hasMessage, row.hasPrimitiveUnbox, row.hasValueClassUnbox)
        guard raw != .max else { return nil }
        return NullAssertPlanResult(probeRoute: UInt8(truncatingIfNeeded: raw), resultRoute: UInt8(truncatingIfNeeded: raw >> 8))
    }
}
struct SubstituteNullabilityScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_4dae71c30d2e8441") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SubstituteNullabilityInput) -> SubstituteNullabilityResult? {
        let raw = entry(row.hasCapture, row.hasEntry, row.nullability, row.concreteNullable)
        guard raw != .max else { return nil }
        return SubstituteNullabilityResult(outcome: UInt8(truncatingIfNeeded: raw))
    }
}
struct SubtypeDecompositionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_813a1d17ee4a8155") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SubtypeDecompositionInput) -> SubtypeDecompositionResult? {
        let raw = entry(row.rightIsNullable, row.shape)
        guard raw != .max else { return nil }
        return SubtypeDecompositionResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct SuspendConversionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_33e5142dd43d9058") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SuspendConversionInput) -> SuspendConversionResult? {
        let raw = entry(row.targetIsSuspendFunction, row.kind, row.isSuspend, row.nonNull)
        guard raw != .max else { return nil }
        return SuspendConversionResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct FlatStringReturnScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_f0f174bb538a2312") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: FlatStringReturnInput) -> FlatStringReturnResult? {
        let raw = entry(row.resultIsAggregate, row.bridgeable)
        guard raw != .max else { return nil }
        return FlatStringReturnResult(mode: UInt8(truncatingIfNeeded: raw))
    }
}
struct PhysicalReprScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_650fa94cb614331c") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: PhysicalReprInput) -> PhysicalReprResult? {
        let raw = entry(row.isStringStruct)
        guard raw != .max else { return nil }
        return PhysicalReprResult(repr: UInt8(truncatingIfNeeded: raw))
    }
}
struct PhysicalFieldIndexScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_2b70f69b6c02194e") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: PhysicalFieldIndexInput) -> PhysicalFieldIndexResult? {
        let raw = entry(row.field)
        guard raw != .max else { return nil }
        return PhysicalFieldIndexResult(index: UInt8(truncatingIfNeeded: raw))
    }
}
struct ValueClassReadPlanScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_0efb9ed278b0d33f") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ValueClassReadPlanInput) -> ValueClassReadPlanResult? {
        let raw = entry(row.executingConstructorThis, row.valueClassReceiver, row.nullableUnderlyingReceiver, row.nullableUnderlyingRepresentation, row.primitivePayloadUnbox, row.nullableReferenceBackedReceiver, row.nonNullValueClassReceiver, row.receiverAlreadyRawPayload)
        guard raw != .max else { return nil }
        return ValueClassReadPlanResult(action: UInt8(truncatingIfNeeded: raw), usesZeroClassID: UInt8(truncatingIfNeeded: raw >> 8))
    }
}
struct SymbolRecognitionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_4972c4aa81fceaa9") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SymbolRecognitionInput) -> SymbolRecognitionResult? {
        let raw = entry(row.first, row.second, row.third, row.fourth, row.fifth, row.count)
        guard raw != .max else { return nil }
        return SymbolRecognitionResult(matched: UInt8(truncatingIfNeeded: raw), consumed: UInt8(truncatingIfNeeded: raw >> 8), symbolCode: UInt8(truncatingIfNeeded: raw >> 16))
    }
}
struct ExternalCalleeNamesScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_ced5abede17e171a") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ExternalCalleeNamesInput) -> ExternalCalleeNamesResult? {
        let raw = entry(row.kind, row.hasValidResolvedSymbol)
        guard raw != .max else { return nil }
        return ExternalCalleeNamesResult(alias: UInt8(truncatingIfNeeded: raw))
    }
}
struct EnumEntriesRewriteScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_1c915984274bedb4") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: EnumEntriesRewriteInput) -> EnumEntriesRewriteResult? {
        let raw = entry(row.isProperty, row.hasEntriesName, row.isSynthetic)
        guard raw != .max else { return nil }
        return EnumEntriesRewriteResult(eligible: UInt8(truncatingIfNeeded: raw))
    }
}
struct PoolPlacementScalar: Sendable {
    private typealias Entry = @convention(c) (UInt16, UInt16, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_02719ffed554c847") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: PoolPlacementInput) -> PoolPlacementResult? {
        let raw = entry(row.occupied, row.existing, row.tag)
        guard raw != .max else { return nil }
        return PoolPlacementResult(index: UInt16(truncatingIfNeeded: raw), slots: UInt8(truncatingIfNeeded: raw >> 16))
    }
}
struct DiagnosticOverflowScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_11055e562f16a978") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: DiagnosticOverflowInput) -> DiagnosticOverflowResult? {
        let raw = entry(row.hasNotice, row.noticeIsError, row.droppedIsError)
        guard raw != .max else { return nil }
        return DiagnosticOverflowResult(action: UInt8(truncatingIfNeeded: raw))
    }
}
struct ReifiedPatchPlanScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_a6de0589930470a3") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ReifiedPatchPlanInput) -> ReifiedPatchPlanResult? {
        let raw = entry(row.operation, row.placeholderOpcode, row.dimensions, row.hasTypeArgument, row.typeNullable, row.markerNullable, row.classCheckSupported, row.stackMapHasNull)
        guard raw != .max else { return nil }
        return ReifiedPatchPlanResult(action: UInt8(truncatingIfNeeded: raw))
    }
}
struct JVMReifiedTypeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_9c02b17ea4dbc018") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMReifiedTypeInput) -> JVMReifiedTypeResult? {
        let raw = entry(row.shape)
        guard raw != .max else { return nil }
        return JVMReifiedTypeResult(step: UInt8(truncatingIfNeeded: raw))
    }
}
struct IntegerNarrowingScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_0d8662100e79fff0") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: IntegerNarrowingInput) -> IntegerNarrowingResult? {
        let raw = entry(row.operation, row.resultKind)
        guard raw != .max else { return nil }
        return IntegerNarrowingResult(plan: UInt16(truncatingIfNeeded: raw))
    }
}
struct JVMNumericConversionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt64
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_058966ac12a1be76") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMNumericConversionInput) -> JVMNumericConversionResult? {
        let raw = entry(row.sourceTag, row.targetTag)
        guard raw != .max else { return nil }
        return JVMNumericConversionResult(plan: UInt32(truncatingIfNeeded: raw))
    }
}
struct JVMAnnotationPrimitiveScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt32) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_a97fa3441ed64440") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMAnnotationPrimitiveInput) -> JVMAnnotationPrimitiveResult? {
        let raw = entry(row.sourceTag, row.targetTag, row.isTaggedIntegral, row.intBits)
        guard raw != .max else { return nil }
        return JVMAnnotationPrimitiveResult(decision: UInt8(truncatingIfNeeded: raw))
    }
}
struct JVMNarrowingOpcodeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_f420f4945be3ca8a") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMNarrowingOpcodeInput) -> JVMNarrowingOpcodeResult? {
        let raw = entry(row.tag)
        guard raw != .max else { return nil }
        return JVMNarrowingOpcodeResult(opcode: UInt8(truncatingIfNeeded: raw))
    }
}
struct JVMMetadataMemberSignatureScalar: Sendable {
    private typealias Entry = @convention(c) (UInt32, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_fead6aa751eadcd5") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMMetadataMemberSignatureInput) -> JVMMetadataMemberSignatureResult? {
        let raw = entry(row.flags, row.hasReceiver)
        guard raw != .max else { return nil }
        return JVMMetadataMemberSignatureResult(eligibility: UInt8(truncatingIfNeeded: raw))
    }
}
struct OverrideVisibilityScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_1769727ea347ca6a") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: OverrideVisibilityInput) -> OverrideVisibilityResult? {
        let raw = entry(row.child, row.base)
        guard raw != .max else { return nil }
        return OverrideVisibilityResult(comparison: UInt8(truncatingIfNeeded: raw))
    }
}
struct ExpressionStartScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_030ccdf12575dd55") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ExpressionStartInput) -> ExpressionStartResult? {
        let raw = entry(row.token)
        guard raw != .max else { return nil }
        return ExpressionStartResult(canStart: UInt8(truncatingIfNeeded: raw))
    }
}
struct BinaryOperatorScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_998a627192747edd") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: BinaryOperatorInput) -> BinaryOperatorResult? {
        let raw = entry(row.token, row.identifier)
        guard raw != .max else { return nil }
        return BinaryOperatorResult(operatorCode: UInt8(truncatingIfNeeded: raw))
    }
}
struct BinaryPrecedenceScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_bed57f38e1b6e045") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: BinaryPrecedenceInput) -> BinaryPrecedenceResult? {
        let raw = entry(row.op)
        guard raw != .max else { return nil }
        return BinaryPrecedenceResult(precedence: UInt8(truncatingIfNeeded: raw))
    }
}
struct AnnotationUseSiteTargetScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_11f16bf41536e6ab") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: AnnotationUseSiteTargetInput) -> AnnotationUseSiteTargetResult? {
        let raw = entry(row.category, row.target)
        guard raw != .max else { return nil }
        return AnnotationUseSiteTargetResult(site: UInt8(truncatingIfNeeded: raw))
    }
}
struct BinaryRightAssociativeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_ffbe6e3098eac370") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: BinaryRightAssociativeInput) -> BinaryRightAssociativeResult? {
        let raw = entry(row.op)
        guard raw != .max else { return nil }
        return BinaryRightAssociativeResult(rightAssociative: UInt8(truncatingIfNeeded: raw))
    }
}
struct ThrownChannelPlanScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_61f91f42219adc76") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ThrownChannelPlanInput) -> ThrownChannelPlanResult? {
        let raw = entry(row.hasSlot, row.hasResult, row.hasCopyTarget)
        guard raw != .max else { return nil }
        return ThrownChannelPlanResult(planCode: UInt8(truncatingIfNeeded: raw))
    }
}
struct AccessorVisibilityScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_e5b213bf67313166") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: AccessorVisibilityInput) -> AccessorVisibilityResult? {
        let raw = entry(row.property, row.getter, row.setter)
        guard raw != .max else { return nil }
        return AccessorVisibilityResult(violations: UInt8(truncatingIfNeeded: raw))
    }
}
struct JVMInverseBranchScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_eb31efc109921687") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: JVMInverseBranchInput) -> JVMInverseBranchResult? {
        let raw = entry(row.opcode)
        guard raw != .max else { return nil }
        return JVMInverseBranchResult(inverse: UInt8(truncatingIfNeeded: raw))
    }
}

struct LeanScalarBindings: Sendable {
    let captureVariance: CaptureVarianceScalar
    let glbDecision: GlbDecisionScalar
    let lubNullability: LubNullabilityScalar
    let nullabilitySubtype: NullabilitySubtypeScalar
    let projectionSubtype: ProjectionSubtypeScalar
    let nominalAlignment: NominalAlignmentScalar
    let safeMemberCall: SafeMemberCallScalar
    let coroutineResumePlan: CoroutineResumePlanScalar
    let nullAssertPlan: NullAssertPlanScalar
    let substituteNullability: SubstituteNullabilityScalar
    let subtypeDecomposition: SubtypeDecompositionScalar
    let suspendConversion: SuspendConversionScalar
    let flatStringReturn: FlatStringReturnScalar
    let physicalRepr: PhysicalReprScalar
    let physicalFieldIndex: PhysicalFieldIndexScalar
    let valueClassReadPlan: ValueClassReadPlanScalar
    let symbolRecognition: SymbolRecognitionScalar
    let externalCalleeNames: ExternalCalleeNamesScalar
    let enumEntriesRewrite: EnumEntriesRewriteScalar
    let poolPlacement: PoolPlacementScalar
    let diagnosticOverflow: DiagnosticOverflowScalar
    let reifiedPatchPlan: ReifiedPatchPlanScalar
    let jVMReifiedType: JVMReifiedTypeScalar
    let integerNarrowing: IntegerNarrowingScalar
    let jVMNumericConversion: JVMNumericConversionScalar
    let jVMAnnotationPrimitive: JVMAnnotationPrimitiveScalar
    let jVMNarrowingOpcode: JVMNarrowingOpcodeScalar
    let jVMMetadataMemberSignature: JVMMetadataMemberSignatureScalar
    let overrideVisibility: OverrideVisibilityScalar
    let expressionStart: ExpressionStartScalar
    let binaryOperator: BinaryOperatorScalar
    let binaryPrecedence: BinaryPrecedenceScalar
    let annotationUseSiteTarget: AnnotationUseSiteTargetScalar
    let binaryRightAssociative: BinaryRightAssociativeScalar
    let thrownChannelPlan: ThrownChannelPlanScalar
    let accessorVisibility: AccessorVisibilityScalar
    let jVMInverseBranch: JVMInverseBranchScalar
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let captureVariance = CaptureVarianceScalar(resolve: resolve) else { return nil }
        self.captureVariance = captureVariance
        guard let glbDecision = GlbDecisionScalar(resolve: resolve) else { return nil }
        self.glbDecision = glbDecision
        guard let lubNullability = LubNullabilityScalar(resolve: resolve) else { return nil }
        self.lubNullability = lubNullability
        guard let nullabilitySubtype = NullabilitySubtypeScalar(resolve: resolve) else { return nil }
        self.nullabilitySubtype = nullabilitySubtype
        guard let projectionSubtype = ProjectionSubtypeScalar(resolve: resolve) else { return nil }
        self.projectionSubtype = projectionSubtype
        guard let nominalAlignment = NominalAlignmentScalar(resolve: resolve) else { return nil }
        self.nominalAlignment = nominalAlignment
        guard let safeMemberCall = SafeMemberCallScalar(resolve: resolve) else { return nil }
        self.safeMemberCall = safeMemberCall
        guard let coroutineResumePlan = CoroutineResumePlanScalar(resolve: resolve) else { return nil }
        self.coroutineResumePlan = coroutineResumePlan
        guard let nullAssertPlan = NullAssertPlanScalar(resolve: resolve) else { return nil }
        self.nullAssertPlan = nullAssertPlan
        guard let substituteNullability = SubstituteNullabilityScalar(resolve: resolve) else { return nil }
        self.substituteNullability = substituteNullability
        guard let subtypeDecomposition = SubtypeDecompositionScalar(resolve: resolve) else { return nil }
        self.subtypeDecomposition = subtypeDecomposition
        guard let suspendConversion = SuspendConversionScalar(resolve: resolve) else { return nil }
        self.suspendConversion = suspendConversion
        guard let flatStringReturn = FlatStringReturnScalar(resolve: resolve) else { return nil }
        self.flatStringReturn = flatStringReturn
        guard let physicalRepr = PhysicalReprScalar(resolve: resolve) else { return nil }
        self.physicalRepr = physicalRepr
        guard let physicalFieldIndex = PhysicalFieldIndexScalar(resolve: resolve) else { return nil }
        self.physicalFieldIndex = physicalFieldIndex
        guard let valueClassReadPlan = ValueClassReadPlanScalar(resolve: resolve) else { return nil }
        self.valueClassReadPlan = valueClassReadPlan
        guard let symbolRecognition = SymbolRecognitionScalar(resolve: resolve) else { return nil }
        self.symbolRecognition = symbolRecognition
        guard let externalCalleeNames = ExternalCalleeNamesScalar(resolve: resolve) else { return nil }
        self.externalCalleeNames = externalCalleeNames
        guard let enumEntriesRewrite = EnumEntriesRewriteScalar(resolve: resolve) else { return nil }
        self.enumEntriesRewrite = enumEntriesRewrite
        guard let poolPlacement = PoolPlacementScalar(resolve: resolve) else { return nil }
        self.poolPlacement = poolPlacement
        guard let diagnosticOverflow = DiagnosticOverflowScalar(resolve: resolve) else { return nil }
        self.diagnosticOverflow = diagnosticOverflow
        guard let reifiedPatchPlan = ReifiedPatchPlanScalar(resolve: resolve) else { return nil }
        self.reifiedPatchPlan = reifiedPatchPlan
        guard let jVMReifiedType = JVMReifiedTypeScalar(resolve: resolve) else { return nil }
        self.jVMReifiedType = jVMReifiedType
        guard let integerNarrowing = IntegerNarrowingScalar(resolve: resolve) else { return nil }
        self.integerNarrowing = integerNarrowing
        guard let jVMNumericConversion = JVMNumericConversionScalar(resolve: resolve) else { return nil }
        self.jVMNumericConversion = jVMNumericConversion
        guard let jVMAnnotationPrimitive = JVMAnnotationPrimitiveScalar(resolve: resolve) else { return nil }
        self.jVMAnnotationPrimitive = jVMAnnotationPrimitive
        guard let jVMNarrowingOpcode = JVMNarrowingOpcodeScalar(resolve: resolve) else { return nil }
        self.jVMNarrowingOpcode = jVMNarrowingOpcode
        guard let jVMMetadataMemberSignature = JVMMetadataMemberSignatureScalar(resolve: resolve) else { return nil }
        self.jVMMetadataMemberSignature = jVMMetadataMemberSignature
        guard let overrideVisibility = OverrideVisibilityScalar(resolve: resolve) else { return nil }
        self.overrideVisibility = overrideVisibility
        guard let expressionStart = ExpressionStartScalar(resolve: resolve) else { return nil }
        self.expressionStart = expressionStart
        guard let binaryOperator = BinaryOperatorScalar(resolve: resolve) else { return nil }
        self.binaryOperator = binaryOperator
        guard let binaryPrecedence = BinaryPrecedenceScalar(resolve: resolve) else { return nil }
        self.binaryPrecedence = binaryPrecedence
        guard let annotationUseSiteTarget = AnnotationUseSiteTargetScalar(resolve: resolve) else { return nil }
        self.annotationUseSiteTarget = annotationUseSiteTarget
        guard let binaryRightAssociative = BinaryRightAssociativeScalar(resolve: resolve) else { return nil }
        self.binaryRightAssociative = binaryRightAssociative
        guard let thrownChannelPlan = ThrownChannelPlanScalar(resolve: resolve) else { return nil }
        self.thrownChannelPlan = thrownChannelPlan
        guard let accessorVisibility = AccessorVisibilityScalar(resolve: resolve) else { return nil }
        self.accessorVisibility = accessorVisibility
        guard let jVMInverseBranch = JVMInverseBranchScalar(resolve: resolve) else { return nil }
        self.jVMInverseBranch = jVMInverseBranch
    }
}
