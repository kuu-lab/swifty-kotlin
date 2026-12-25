import ParserProofs.ObjectAccessorScan

set_option warningAsError true

section

/- Original module: InlineAccessorBodyBoundary. -/

namespace ParserProofs.Runtime.InlineAccessorBodyBoundary

structure Input where
  tokens : Array UInt64

structure Result where
  position : UInt64

private def trackAngle (angle kind : Nat) : Nat :=
  match kind with
  | 22 => angle + 1
  | 23 => angle - 1
  | _ => angle

private def isBodyStart (kind : Nat) : Bool :=
  kind == 7 || kind == 8

private def parenthesisAfterClose (tokens : Array Nat) : Array Nat := Id.run do
  let mut closeAfter := Array.replicate tokens.size 0
  let mut opens : Array Nat := #[]
  for index in [0:tokens.size] do
    let kind := tokens.getD index 0
    if kind % 256 == 5 then
      opens := opens.push index
    else if kind % 256 == 6 then
      match opens.back? with
      | some openIdx =>
        opens := opens.pop
        closeAfter := closeAfter.setIfInBounds openIdx (index + 1)
      | none => pure ()
  return closeAfter

private def topLevelBodyAfter (tokens : Array Nat) : Array Bool := Id.run do
  let mut bodyHere := Array.mkEmpty tokens.size
  let mut depth : ParserProofs.OADepth := ⟨0, 0, 0⟩
  let mut angle := 0
  for index in [0:tokens.size] do
    let kind := tokens.getD index 0
    bodyHere := bodyHere.push (depth.isTop && angle == 0 && isBodyStart kind)
    depth := depth.track kind
    angle := trackAngle angle kind
  let mut result := Array.replicate (tokens.size + 1) false
  let mut seen := false
  for offset in [0:tokens.size] do
    let index := tokens.size - 1 - offset
    if bodyHere.getD index false then
      seen := true
    result := result.setIfInBounds index seen
  return result

private def accessorAfterClose (tokens : Array Nat) (parenAfterClose : Array Nat)
    (index kind : Nat) : Nat := Id.run do
  let openIndex := index + 1
  if openIndex >= tokens.size || tokens.getD openIndex 0 != 5 then
    return 0
  if kind == 1 then
    if openIndex + 1 < tokens.size && tokens.getD (openIndex + 1) 0 == 6 then
      return openIndex + 2
    return 0
  return parenAfterClose.getD openIndex 0

private def validAccessorTail (tokens : Array Nat) (bodyAfter : Array Bool) (afterClose : Nat) : Bool :=
  if afterClose == 0 || afterClose >= tokens.size then false
  else
    let next := tokens.getD afterClose 0
    if next == 21 then bodyAfter.getD (afterClose + 1) false
    else isBodyStart next

private def parameterCountersBalanced (tokens : Array Nat) (openIndex afterClose : Nat) : Bool := Id.run do
  let closeIndex := afterClose - 1
  let mut depth : ParserProofs.OADepth := ⟨0, 0, 0⟩
  let mut angle := 0
  for index in [openIndex + 1:closeIndex] do
    let kind := tokens.getD index 0
    depth := depth.track kind
    angle := trackAngle angle kind
  return depth.isTop && angle == 0

/-- Fast implementation of the proof-level scanner. Parenthesis matches and
    top-level body-start positions are precomputed once, so ordinary balanced
    headers are validated in constant time instead of rescanning their suffix.
    Headers whose parameter list leaves unbalanced type-scan counters use the
    proof-level scanner as an exact compatibility fallback. -/
def findFast (tokens : Array Nat) : Nat := Id.run do
  let parenAfterClose := parenthesisAfterClose tokens
  let bodyAfter := topLevelBodyAfter tokens
  let mut depth : ParserProofs.OADepth := ⟨0, 0, 0⟩
  let mut angle := 0
  let mut afterNavigation := false
  for index in [0:tokens.size] do
    let kind := tokens.getD index 0
    if (kind == 1 || kind == 2) && !afterNavigation && depth.isTop && angle == 0 then
      let afterClose := accessorAfterClose tokens parenAfterClose index kind
      if afterClose != 0 then
        if kind == 2 && !(parameterCountersBalanced tokens (index + 1) afterClose) then
          return ParserProofs.InlineAccessorBodyBoundary.find tokens.toList
        if validAccessorTail tokens bodyAfter afterClose then
          return index + 1
    depth := depth.track kind
    angle := trackAngle angle kind
    afterNavigation := kind == 24
  return 0

-- @describe word ParserProofs.Runtime.InlineAccessorBodyBoundary.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (findFast (input.tokens.map UInt64.toNat))⟩

end ParserProofs.Runtime.InlineAccessorBodyBoundary

end

section

/- Original module: ObjectAccessorRuntime. -/

/-
Record-shaped object accessor scan for the generated word binding.
-/
namespace ParserProofs.Runtime.ObjectAccessorScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  startIndex : UInt64
  allowIncomplete : Bool

structure Result where
  position : UInt64

-- @describe word ParserProofs.Runtime.ObjectAccessorScan.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (oaScan (input.tokens.toList.map UInt64.toNat) input.startIndex.toNat input.allowIncomplete)⟩

end ParserProofs.Runtime.ObjectAccessorScan

namespace ParserProofs.Runtime.ObjectLiteralPropertyRouting

structure Input where
  tokens : Array UInt64

structure Result where
  declarationPosition : UInt64
  useDeclarationBuilder : Bool
  suffixCandidates : Array UInt64

-- The low bit identifies the suffix; the remaining bits hold its one-based position.
private def encodeSuffix : ObjectLiteralPropertySuffix → UInt64
  | .accessors position => UInt64.ofNat (2 * position)
  | .delegate position => UInt64.ofNat (2 * position + 1)

-- @describe word ParserProofs.Runtime.ObjectLiteralPropertyRouting.run
def run (input : Input) : Result :=
  let plan := planObjectLiteralProperty (input.tokens.toList.map UInt64.toNat)
  ⟨UInt64.ofNat plan.declarationPosition, plan.useDeclarationBuilder,
    (plan.suffixCandidates.map encodeSuffix).toArray⟩

end ParserProofs.Runtime.ObjectLiteralPropertyRouting

end
