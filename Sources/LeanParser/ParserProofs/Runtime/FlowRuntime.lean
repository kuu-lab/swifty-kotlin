import ParserProofs.Flow

set_option warningAsError true

/-
Word-ABI request and result for Flow builder lowering decisions.
-/

namespace ParserProofs.Runtime.FlowBuilderRewritePlan

structure Input where
  callee : UInt64
  hasSymbol : UInt64
  symbolResolved : UInt64
  symbolSynthetic : UInt64
  symbolSourceBacked : UInt64
  externalLink : UInt64
  argumentCount : UInt64
  hasResult : UInt64

structure Result where
  bridge : UInt64
  appendEnvironmentArgument : UInt64
  trackResultAsFlow : UInt64

private def decodeCallee (tag : UInt64) : ParserProofs.FlowBuilderCallee :=
  match tag with
  | 1 => .flow
  | 2 => .channelFlow
  | 3 => .callbackFlow
  | 4 => .channelFlowBridge
  | 5 => .callbackFlowBridge
  | _ => .other

private def decodeExternalLink (tag : UInt64) : ParserProofs.FlowBuilderExternalLink :=
  match tag with
  | 1 => .sourceBacked
  | 2 => .channelFlowBridge
  | 3 => .callbackFlowBridge
  | 4 => .other
  | _ => .none

private def encodeBridge : ParserProofs.FlowBuilderBridge → UInt64
  | .none => 0
  | .flow => 1
  | .channelFlow => 2
  | .callbackFlow => 3

-- @describe word ParserProofs.Runtime.FlowBuilderRewritePlan.run
def run (input : Input) : Result :=
  let semantic : ParserProofs.FlowBuilderRewriteInput := {
    callee := decodeCallee input.callee
    hasSymbol := input.hasSymbol != 0
    symbolResolved := input.symbolResolved != 0
    symbolSynthetic := input.symbolSynthetic != 0
    symbolSourceBacked := input.symbolSourceBacked != 0
    externalLink := decodeExternalLink input.externalLink
    argumentCount := input.argumentCount.toNat
    hasResult := input.hasResult != 0
  }
  let decision := ParserProofs.flowBuilderRewriteDecision semantic
  {
    bridge := encodeBridge decision.bridge
    appendEnvironmentArgument := if decision.appendEnvironmentArgument then 1 else 0
    trackResultAsFlow := if decision.trackResultAsFlow then 1 else 0
  }

end ParserProofs.Runtime.FlowBuilderRewritePlan

/-
Word-ABI wrapper for the symbol-backed Flow consume ownership decision.
-/

namespace ParserProofs.Runtime.FlowHandleConsumePlan

structure Input where
  isSymbolBacked : UInt8
  hasRemainingConsumes : UInt8
  remainingConsumes : UInt64
  isLiveAfter : UInt8

structure Result where
  valid : UInt8
  retainForConsume : UInt8
  updatesRemainingConsumes : UInt8
  remainingConsumes : UInt64
  releaseAfterConsume : UInt8

private def asTag (value : Bool) : UInt8 := if value then 1 else 0

-- @describe word ParserProofs.Runtime.FlowHandleConsumePlan.run
def run (input : Input) : Result :=
  let decision := ParserProofs.FlowHandleConsumePlan.plan {
    isSymbolBacked := input.isSymbolBacked != 0
    remainingConsumes := if input.hasRemainingConsumes != 0 then some input.remainingConsumes.toNat else none
    isLiveAfter := input.isLiveAfter != 0
  }
  let (updates, remaining) := match decision.updatedRemainingConsumes with
    | some count => ((1 : UInt8), UInt64.ofNat count)
    | none => ((0 : UInt8), input.remainingConsumes)
  {
    valid := 1
    retainForConsume := asTag decision.retainForConsume
    updatesRemainingConsumes := updates
    remainingConsumes := remaining
    releaseAfterConsume := asTag decision.releaseAfterConsume
  }

end ParserProofs.Runtime.FlowHandleConsumePlan

/-
Input layout: [expressionCount, familyCount, escapedCount, siteCount,
  familyRoot, familyAliasCount, familyAlias..., ..., escaped...,
  siteFamilyIndex, siteValueCount, siteValue..., ...].
Output contains eligible family positions.
-/

namespace ParserProofs.Runtime.FlowOwnershipPlan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  eligibleRoots : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def readIndices (values : Array UInt64) (size cursor count upperBound : Nat) :
    Option (Array Nat × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ size - cursor)
  let mut indices := #[]
  for offset in [:count] do
    let index := (inputAt values (cursor + offset)).toNat
    guard (index < upperBound)
    indices := indices.push index
  return (indices, cursor + count)

private def readFamilies (values : Array UInt64) (size cursor count expressionCount : Nat) :
    Option (Array ParserProofs.FlowOwnershipPlan.Family × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ (size - cursor) / 2)
  let mut families := #[]
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ size)
    let root := (inputAt values next).toNat
    let aliasCount := (inputAt values (next + 1)).toNat
    guard (root < expressionCount)
    guard (aliasCount ≤ size - next - 2)
    let (aliases, afterAliases) ← readIndices values size (next + 2) aliasCount expressionCount
    guard (aliases.contains root)
    families := families.push ⟨root, aliases⟩
    next := afterAliases
  return (families, next)

private def readSites (values : Array UInt64) (size cursor count familyCount expressionCount : Nat) :
    Option (Array ParserProofs.FlowOwnershipPlan.LiveOut × Nat) := do
  guard (cursor ≤ size)
  guard (count ≤ (size - cursor) / 2)
  let mut sites := #[]
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ size)
    let familyIndex := (inputAt values next).toNat
    let valueCount := (inputAt values (next + 1)).toNat
    guard (familyIndex < familyCount)
    guard (valueCount ≤ size - next - 2)
    let (values, afterValues) ← readIndices values size (next + 2) valueCount expressionCount
    sites := sites.push ⟨familyIndex, values⟩
    next := afterValues
  return (sites, next)

-- @describe word ParserProofs.Runtime.FlowOwnershipPlan.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 4 then ⟨0, #[]⟩ else
  let expressionCount := (inputAt values 0).toNat
  let familyCount := (inputAt values 1).toNat
  let escapedCount := (inputAt values 2).toNat
  let siteCount := (inputAt values 3).toNat
  if familyCount > 0 && expressionCount == 0 then ⟨0, #[]⟩ else
  match readFamilies values values.size 4 familyCount expressionCount with
  | none => ⟨0, #[]⟩
  | some (families, afterFamilies) =>
    match readIndices values values.size afterFamilies escapedCount expressionCount with
    | none => ⟨0, #[]⟩
    | some (escaped, afterEscaped) =>
      match readSites values values.size afterEscaped siteCount familyCount expressionCount with
      | none => ⟨0, #[]⟩
      | some (sites, afterSites) =>
        if afterSites != values.size then ⟨0, #[]⟩ else
        let eligible := ParserProofs.FlowOwnershipPlan.eligibleRootPositions families escaped sites
        ⟨1, eligible.map UInt64.ofNat⟩

end ParserProofs.Runtime.FlowOwnershipPlan

namespace ParserProofs.Runtime.FlowRewriteCandidate

structure FlowRewriteScalarInput where
  hasSymbol : UInt8
  symbolIsSynthetic : UInt8
  symbolIsSourceBacked : UInt8
  linkNameIsSourceBacked : UInt8
  calleeTag : UInt8
  argumentCount : UInt8
  hasIntegerRuntimeTag : UInt8
  runtimeTag : UInt8

structure FlowRewriteScalarResult where
  isRewriteCandidate : UInt8
  isTransformEmitCall : UInt8

-- @describe scalar ParserProofs.Runtime.FlowRewriteCandidate.run
def run (input : FlowRewriteScalarInput) : FlowRewriteScalarResult :=
  let decision := ParserProofs.flowRewriteDecision {
    hasSymbol := input.hasSymbol
    symbolIsSynthetic := input.symbolIsSynthetic
    symbolIsSourceBacked := input.symbolIsSourceBacked
    linkNameIsSourceBacked := input.linkNameIsSourceBacked
    calleeTag := input.calleeTag
    argumentCount := input.argumentCount
    hasIntegerRuntimeTag := input.hasIntegerRuntimeTag
    runtimeTag := input.runtimeTag
  }
  {
    isRewriteCandidate := if decision.isRewriteCandidate then 1 else 0
    isTransformEmitCall := if decision.isTransformEmitCall then 1 else 0
  }

end ParserProofs.Runtime.FlowRewriteCandidate
