import ParserProofs.Runtime.ParameterPrefixes

namespace ParserProofs.PrimaryConstructorHeader

open TypeArguments.FFI

structure AnnotationRange where
  start : Nat
  nameStart : Nat
  nameEnd : Nat
  argumentsStart : Nat
  endIndex : Nat
  deriving DecidableEq, Repr

structure Scan where
  stopIndex : Nat
  modifiers : List Nat
  annotations : List AnnotationRange
  deriving DecidableEq, Repr

-- An unclosed argument to the annotation's name leaves the opening `<` for the header scan.
def closedAngleEnd (input : Input) (index : Nat) (angles : Int) (depth : GroupDepth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match angleStep (input.get index).kind angles depth with
    | .eof => none
    | .closed => some (index + 1)
    | .advance angles depth => closedAngleEnd input (index + 1) angles depth fuel

def annotationRange (input : Input) (index : Nat) : Option AnnotationRange := do
  let nameStart := annotationName input (index + 1)
  if !(input.get nameStart).identifierLike then none else
    let nameEnd := endOfAnnotationName input nameStart
    let argumentsStart := if (input.get nameEnd).kind == .openAngle then
        (closedAngleEnd input nameEnd 0 {} (input.count - nameEnd)).getD nameEnd
      else nameEnd
    let endIndex := if (input.get argumentsStart).kind == .openParen then
        offsetPastParens input argumentsStart none
      else argumentsStart
    some ⟨index, nameStart, nameEnd, argumentsStart, endIndex⟩

structure Depth where
  angles : Nat := 0
  groups : GroupDepth := {}

def Depth.isTopLevel (depth : Depth) : Bool :=
  depth.angles == 0 && depth.groups.paren == 0 && depth.groups.bracket == 0 && depth.groups.brace == 0

def Depth.step (depth : Depth) (kind : Kind) : Depth :=
  match kind with
  | .openAngle => { depth with angles := depth.angles + 1 }
  | .closeAngle => { depth with angles := depth.angles - 1 }
  | _ => { depth with groups := depth.groups.step kind }

def stopsHeader (kind : Kind) : Bool :=
  kind == .constructorKeyword || kind == .openParen || kind == .colon || kind == .openBrace

def scanHeader (input : Input) (index : Nat) (depth : Depth)
    (modifiers : List Nat) (annotations : List AnnotationRange) : Nat → Scan
  | 0 => ⟨index, modifiers.reverse, annotations.reverse⟩
  | fuel + 1 =>
    if index >= input.count then ⟨index, modifiers.reverse, annotations.reverse⟩ else
      let kind := (input.get index).kind
      if !depth.isTopLevel then
        scanHeader input (index + 1) (depth.step kind) modifiers annotations fuel
      else if stopsHeader kind then ⟨index, modifiers.reverse, annotations.reverse⟩
      else if kind == .at then
        match annotationRange input index with
        | some range => scanHeader input range.endIndex depth modifiers (range :: annotations) fuel
        | none => scanHeader input (index + 1) depth modifiers annotations fuel
      else
        let modifiers := if kind == .modifier then index :: modifiers else modifiers
        scanHeader input (index + 1) (depth.step kind) modifiers annotations fuel

def scanAfterClass (input : Input) (index : Nat) : Nat → Scan
  | 0 => ⟨index, [], []⟩
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == .identifier || kind == .backtickedIdentifier then
      scanHeader input (index + 1) {} [] [] fuel
    else scanAfterClass input (index + 1) fuel

def scan (input : Input) (start : Nat) : Scan :=
  scanAfterClass input start (input.count - start)

theorem insideTypeArgumentsAdvances (inBounds : index < input.count) (nested : 0 < depth.angles) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      scanHeader input (index + 1) (depth.step (input.get index).kind) modifiers annotations fuel := by
  have nonzero : depth.angles ≠ 0 := by omega
  simp [scanHeader, Nat.not_le.mpr inBounds, Depth.isTopLevel, nonzero]

theorem outerTerminatorStops (inBounds : index < input.count) (top : depth.isTopLevel = true)
    (terminator : stopsHeader (input.get index).kind = true) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      ⟨index, modifiers.reverse, annotations.reverse⟩ := by
  simp [scanHeader, Nat.not_le.mpr inBounds, top, terminator]

theorem missingAnnotationNameAdvances (inBounds : index < input.count) (top : depth.isTopLevel = true)
    (atSign : (input.get index).kind = .at)
    (missing : (input.get (annotationName input (index + 1))).identifierLike = false) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      scanHeader input (index + 1) depth modifiers annotations fuel := by
  simp [scanHeader, Nat.not_le.mpr inBounds, top, atSign, stopsHeader, annotationRange, missing]

end ParserProofs.PrimaryConstructorHeader
