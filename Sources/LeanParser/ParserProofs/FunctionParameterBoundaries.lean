import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace FunctionParameterBoundaries

open TypeArguments.FFI

structure BracketDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
  deriving DecidableEq

def BracketDepth.isAtTopLevel (depth : BracketDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def BracketDepth.track (depth : BracketDepth) : Kind → BracketDepth
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .templateStart => { depth with template := depth.template + 1 }
  | .templateEnd => { depth with template := depth.template - 1 }
  | _ => depth

structure Boundary where
  separator : Nat
  typeStart : Nat
  hasComma : Bool
  deriving DecidableEq

def parameterTypeStart (input : Input) (segmentStart segmentEnd : Nat)
    (labelColonIndex : Option Nat) : Nat :=
  match labelColonIndex with
  | none => segmentStart
  | some colonIndex =>
    if decide (segmentStart < colonIndex) && decide (colonIndex < segmentEnd) &&
        (input.get (colonIndex - 1)).identifierLike then
      colonIndex + 1
    else segmentStart

def observeLabelColon (input : Input) (index : Nat) (depth : BracketDepth)
    (labelColonIndex : Option Nat) : Option Nat :=
  if depth.isAtTopLevel && (input.get index).kind == .colon && labelColonIndex.isNone then
    some index
  else labelColonIndex

def scanBoundary (input : Input) (segmentStart segmentEnd index : Nat)
    (depth : BracketDepth) (labelColonIndex : Option Nat) : Nat → Boundary
  | 0 => ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩
  | work + 1 =>
    if index < segmentEnd then
      let token := input.get index
      if depth.isAtTopLevel && token.kind == .comma then
        ⟨index, parameterTypeStart input segmentStart index labelColonIndex, true⟩
      else
        scanBoundary input segmentStart segmentEnd (index + 1) (depth.track token.kind)
          (observeLabelColon input index depth labelColonIndex) work
    else ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩
termination_by work => work

def nextBoundary (input : Input) (segmentStart segmentEnd : Nat) : Option Boundary :=
  if segmentStart ≤ segmentEnd then
    some (scanBoundary input segmentStart segmentEnd segmentStart {} none (segmentEnd - segmentStart))
  else none

theorem parameterTypeStartBounds (input : Input) (segmentStart segmentEnd : Nat)
    (labelColonIndex : Option Nat) (ordered : segmentStart ≤ segmentEnd) :
    segmentStart ≤ parameterTypeStart input segmentStart segmentEnd labelColonIndex ∧
      parameterTypeStart input segmentStart segmentEnd labelColonIndex ≤ segmentEnd := by
  cases labelColonIndex with
  | none =>
    simp [parameterTypeStart]
    omega
  | some colonIndex =>
    by_cases before : segmentStart < colonIndex
    · by_cases after : colonIndex < segmentEnd
      · by_cases label : (input.get (colonIndex - 1)).identifierLike
        · simp [parameterTypeStart, before, after, label]
          omega
        · simp [parameterTypeStart, before, after, label]
          omega
      · simp [parameterTypeStart, before, after]
        omega
    · simp [parameterTypeStart, before]
      omega

theorem scanBoundaryBounds (startBefore : segmentStart ≤ index) (indexBefore : index ≤ segmentEnd) :
    segmentStart ≤ (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator ∧
      (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator ≤ segmentEnd ∧
      segmentStart ≤ (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).typeStart ∧
      (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).typeStart ≤
        (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator := by
  induction work generalizing index depth labelColonIndex with
  | zero =>
    simp [scanBoundary]
    have typeBounds := parameterTypeStartBounds input segmentStart segmentEnd labelColonIndex (by omega)
    omega
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .comma
      · simp [scanBoundary, beforeEnd, separator, token]
        have typeBounds := parameterTypeStartBounds input segmentStart index labelColonIndex (by omega)
        omega
      · simp [scanBoundary, beforeEnd, separator, token]
        have advanced := ih (index := index + 1) (depth := depth.track token.kind)
          (labelColonIndex := observeLabelColon input index depth labelColonIndex) (by omega) (by omega)
        exact advanced
    · have atEnd : index = segmentEnd := by omega
      simp [scanBoundary, beforeEnd, atEnd]
      have typeBounds := parameterTypeStartBounds input segmentStart segmentEnd labelColonIndex (by omega)
      omega

theorem nextBoundaryBounds (ordered : segmentStart ≤ segmentEnd)
    (boundary : nextBoundary input segmentStart segmentEnd = some result) :
    segmentStart ≤ result.separator ∧ result.separator ≤ segmentEnd ∧
      segmentStart ≤ result.typeStart ∧ result.typeStart ≤ result.separator := by
  unfold nextBoundary at boundary
  simp only [if_pos ordered, Option.some.injEq] at boundary
  subst result
  exact scanBoundaryBounds (input := input) (by omega) (by omega)

theorem scanBoundaryAdvancesWhenNotSeparator (beforeEnd : index < segmentEnd)
    (notSeparator : (depth.isAtTopLevel && (input.get index).kind == .comma) = false) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      scanBoundary input segmentStart segmentEnd (index + 1) (depth.track (input.get index).kind)
        (observeLabelColon input index depth labelColonIndex) work := by
  simp [scanBoundary, beforeEnd, notSeparator]

theorem scanBoundaryAdvancesPastNestedComma (beforeEnd : index < segmentEnd)
    (nested : depth.isAtTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      scanBoundary input segmentStart segmentEnd (index + 1) (depth.track .comma)
        (observeLabelColon input index depth labelColonIndex) work := by
  have notSeparator : (depth.isAtTopLevel && (input.get index).kind == .comma) = false := by
    simp [nested]
  have advanced := scanBoundaryAdvancesWhenNotSeparator
    (input := input) (segmentStart := segmentStart) (segmentEnd := segmentEnd)
    (index := index) (depth := depth) (labelColonIndex := labelColonIndex) (work := work)
    beforeEnd notSeparator
  simpa [comma] using advanced

theorem scanBoundaryStopsAtTopLevelComma (beforeEnd : index < segmentEnd)
    (topLevel : depth.isAtTopLevel = true)
    (comma : (input.get index).kind = .comma) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      ⟨index, parameterTypeStart input segmentStart index labelColonIndex, true⟩ := by
  simp [scanBoundary, beforeEnd, topLevel, comma]

theorem scanBoundaryStopsAtRangeEnd (atEnd : index = segmentEnd) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex work =
      ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩ := by
  subst index
  induction work with
  | zero => simp [scanBoundary]
  | succ work ih => simp [scanBoundary]

theorem scanBoundaryHasCommaExactlyBeforeRangeEnd :
    (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).hasComma =
      decide ((scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator <
        segmentEnd) := by
  induction work generalizing index depth labelColonIndex with
  | zero => simp [scanBoundary]
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .comma
      · simp [scanBoundary, beforeEnd, separator, token]
      · simp [scanBoundary, beforeEnd, separator, token]
        exact ih (index := index + 1) (depth := depth.track token.kind)
          (labelColonIndex := observeLabelColon input index depth labelColonIndex)
    · simp [scanBoundary, beforeEnd]

theorem parameterTypeStartAfterLabelColon (labelBefore : segmentStart < colonIndex)
    (colonBeforeEnd : colonIndex < segmentEnd)
    (labelName : (input.get (colonIndex - 1)).identifierLike = true) :
    parameterTypeStart input segmentStart segmentEnd (some colonIndex) = colonIndex + 1 := by
  simp [parameterTypeStart, labelBefore, colonBeforeEnd, labelName]

theorem acceptedCommaMakesProgress (result : Boundary) (segmentStart : Nat)
    (typeStartsInRange : segmentStart ≤ result.typeStart)
    (hasType : result.typeStart < result.separator) (comma : result.hasComma = true) :
    result.hasComma = true ∧ segmentStart < result.separator + 1 := by
  exact ⟨comma, by omega⟩

theorem acceptedTrailingCommaAdvancesWithinRange (result : Boundary) (segmentStart segmentEnd : Nat)
    (typeStartsInRange : segmentStart ≤ result.typeStart)
    (hasType : result.typeStart < result.separator)
    (comma : result.hasComma = true)
    (separatorBeforeEnd : result.separator < segmentEnd) :
    result.hasComma = true ∧ segmentStart < result.separator + 1 ∧ result.separator + 1 ≤ segmentEnd := by
  exact ⟨comma, by omega, by omega⟩

def scanDefaultValueSeparator (input : Input) (segmentEnd index : Nat)
    (depth : BracketDepth) : Nat → Option Nat
  | 0 => none
  | work + 1 =>
    if index < segmentEnd then
      let token := input.get index
      if depth.isAtTopLevel && token.kind == .assign then some index
      else scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track token.kind) work
    else none
termination_by work => work

def defaultValueSeparator (input : Input) (segmentStart segmentEnd : Nat) : Option Nat :=
  if segmentStart ≤ segmentEnd then
    scanDefaultValueSeparator input segmentEnd segmentStart {} (segmentEnd - segmentStart)
  else none

theorem scanDefaultValueSeparatorStopsAtTopLevelAssign
    (beforeEnd : index < segmentEnd)
    (topLevel : depth.isAtTopLevel = true)
    (assign : (input.get index).kind = .assign) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) = some index := by
  simp [scanDefaultValueSeparator, beforeEnd, topLevel, assign]

theorem scanDefaultValueSeparatorResumesAfterNestedAssign
    (beforeEnd : index < segmentEnd)
    (nested : depth.isAtTopLevel = false)
    (assign : (input.get index).kind = .assign) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) =
      scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track .assign) work := by
  simp [scanDefaultValueSeparator, beforeEnd, nested, assign]

theorem scanDefaultValueSeparatorResumesAfterOtherToken
    (beforeEnd : index < segmentEnd)
    (notSeparator : (depth.isAtTopLevel && (input.get index).kind == .assign) = false) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) =
      scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track (input.get index).kind) work := by
  simp [scanDefaultValueSeparator, beforeEnd, notSeparator]

theorem scanDefaultValueSeparatorStopsAtRangeEnd
    (atEnd : index = segmentEnd) :
    scanDefaultValueSeparator input segmentEnd index depth work = none := by
  subst index
  cases work <;> simp [scanDefaultValueSeparator]

theorem scanDefaultValueSeparatorBounds (input : Input) (segmentEnd index : Nat)
    (depth : BracketDepth) (work result : Nat)
    (indexBeforeEnd : index ≤ segmentEnd)
    (hit : scanDefaultValueSeparator input segmentEnd index depth work = some result) :
    index ≤ result ∧ result < segmentEnd := by
  induction work generalizing index depth result with
  | zero => simp [scanDefaultValueSeparator] at hit
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .assign
      · simp [scanDefaultValueSeparator, beforeEnd, separator, token] at hit
        cases hit
        omega
      · have restHit :
          scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track token.kind) work = some result := by
          simpa [scanDefaultValueSeparator, beforeEnd, separator, token] using hit
        have restBounds := ih (index := index + 1) (depth := depth.track token.kind)
          (result := result) (by omega) restHit
        omega
    · simp [scanDefaultValueSeparator, beforeEnd] at hit

theorem defaultValueSeparatorHitInRange (ordered : segmentStart ≤ segmentEnd)
    (hit : defaultValueSeparator input segmentStart segmentEnd = some result) :
    segmentStart ≤ result ∧ result < segmentEnd := by
  unfold defaultValueSeparator at hit
  simp only [if_pos ordered] at hit
  exact scanDefaultValueSeparatorBounds input segmentEnd segmentStart {} (segmentEnd - segmentStart)
    result (by omega) hit

end FunctionParameterBoundaries
