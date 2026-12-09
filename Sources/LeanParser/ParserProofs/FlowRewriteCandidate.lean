namespace ParserProofs

inductive FlowRewriteCallee where
  | other
  | flowCreate
  | flowEmit
  | flowCollect
  | flowCollectLatest
  | flowToList
  | flowFirst
  | flowSingle
  deriving DecidableEq, Repr

def decodeFlowRewriteCallee (tag : UInt8) : FlowRewriteCallee :=
  match tag with
  | 1 => .flowCreate
  | 2 => .flowEmit
  | 3 => .flowCollect
  | 4 => .flowCollectLatest
  | 5 => .flowToList
  | 6 => .flowFirst
  | 7 => .flowSingle
  | _ => .other

def isKnownFlowBridge : FlowRewriteCallee → Bool
  | .flowCreate | .flowEmit | .flowCollect | .flowCollectLatest |
    .flowToList | .flowFirst | .flowSingle => true
  | .other => false

structure FlowRewriteInput where
  hasSymbol : UInt8
  symbolIsSynthetic : UInt8
  symbolIsSourceBacked : UInt8
  linkNameIsSourceBacked : UInt8
  calleeTag : UInt8
  argumentCount : UInt8
  hasIntegerRuntimeTag : UInt8
  runtimeTag : UInt8
  deriving DecidableEq, Repr

structure FlowRewriteDecision where
  isRewriteCandidate : Bool
  isTransformEmitCall : Bool
  deriving DecidableEq, Repr

def hasRealDeclaration (input : FlowRewriteInput) : Bool :=
  input.hasSymbol != 0 &&
    (input.symbolIsSynthetic == 0 ||
      (input.symbolIsSourceBacked != 0 && input.linkNameIsSourceBacked != 0))

def isFlowRewriteCandidate (input : FlowRewriteInput) : Bool :=
  isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) || !hasRealDeclaration input

def isTransformRuntimeTag (tag : UInt8) : Bool :=
  tag == 1 || tag == 2 || tag == 3 ||
    (tag >= 6 && tag <= 8) || (tag >= 11 && tag <= 18)

def isFlowTransformEmitCall (input : FlowRewriteInput) : Bool :=
  decodeFlowRewriteCallee input.calleeTag == .flowEmit &&
    input.argumentCount == 3 &&
    input.hasIntegerRuntimeTag != 0 &&
    isTransformRuntimeTag input.runtimeTag

def flowRewriteDecision (input : FlowRewriteInput) : FlowRewriteDecision := {
  isRewriteCandidate := isFlowRewriteCandidate input
  isTransformEmitCall := isFlowTransformEmitCall input
}

theorem known_bridge_is_always_a_rewrite_candidate (input : FlowRewriteInput)
    (h : isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) = true) :
    isFlowRewriteCandidate input = true := by
  simp [isFlowRewriteCandidate, h]

theorem real_non_bridge_declaration_is_preserved (input : FlowRewriteInput)
    (hbridge : isKnownFlowBridge (decodeFlowRewriteCallee input.calleeTag) = false)
    (hreal : hasRealDeclaration input = true) :
    isFlowRewriteCandidate input = false := by
  simp [isFlowRewriteCandidate, hbridge, hreal]

theorem transform_emit_requires_three_arguments (input : FlowRewriteInput)
    (h : input.argumentCount != 3) :
    isFlowTransformEmitCall input = false := by
  have hneq : input.argumentCount ≠ 3 := by
    intro heq
    rw [heq] at h
    simp at h
  simp [isFlowTransformEmitCall, hneq]

theorem transform_emit_rejects_unrecognized_runtime_tags (input : FlowRewriteInput)
    (h : isTransformRuntimeTag input.runtimeTag = false) :
    isFlowTransformEmitCall input = false := by
  simp [isFlowTransformEmitCall, h]

theorem transform_emit_rejects_non_integer_runtime_tags (input : FlowRewriteInput)
    (h : input.hasIntegerRuntimeTag = 0) :
    isFlowTransformEmitCall input = false := by
  simp [isFlowTransformEmitCall, h]

end ParserProofs
