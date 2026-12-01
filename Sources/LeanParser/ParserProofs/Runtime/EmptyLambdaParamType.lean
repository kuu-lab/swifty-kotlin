import ParserProofs.Runtime.ParameterPrefixes

set_option warningAsError true

namespace TypeArguments.FFI

def emptyLambdaParamTypeArrowAt (depth : WhenSubjectTypeDepth) (previousWasColon : Bool)
    (kind : Kind) : Bool :=
  depth.isTopLevel && previousWasColon && kind == .arrow

theorem emptyLambdaParamTypeArrowRequiresTopLevelColon
    (candidate : emptyLambdaParamTypeArrowAt depth previousWasColon kind = true) :
    depth.isTopLevel = true ∧ previousWasColon = true ∧ kind = .arrow := by
  simp [emptyLambdaParamTypeArrowAt] at candidate
  rcases candidate with ⟨⟨topLevel, previousIsColon⟩, arrow⟩
  exact ⟨topLevel, previousIsColon, arrow⟩

theorem nestedArrowIsNotEmptyLambdaParamTypeArrow
    (nested : depth.isTopLevel = false) :
    emptyLambdaParamTypeArrowAt depth true .arrow = false := by
  simp [emptyLambdaParamTypeArrowAt, nested]

def findEmptyLambdaParamTypeArrow (input : Input) (index : Nat)
    (depth : WhenSubjectTypeDepth) (previousWasColon : Bool) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == .eof then none
    else if emptyLambdaParamTypeArrowAt depth previousWasColon kind then some index
    else findEmptyLambdaParamTypeArrow input (index + 1) (depth.step kind) (kind == .colon) fuel
termination_by structural fuel => fuel

theorem findEmptyLambdaParamTypeArrowStopsAtCurrentCandidate
    (topLevel : depth.isTopLevel = true)
    (previousIsColon : previousWasColon = true)
    (arrow : (input.get index).kind = .arrow) :
    findEmptyLambdaParamTypeArrow input index depth previousWasColon (fuel + 1) = some index := by
  simp [findEmptyLambdaParamTypeArrow, emptyLambdaParamTypeArrowAt, topLevel, previousIsColon, arrow]

theorem findEmptyLambdaParamTypeArrowSkipsNestedArrow
    (nested : depth.isTopLevel = false)
    (previousIsColon : previousWasColon = true)
    (arrow : (input.get index).kind = .arrow) :
    findEmptyLambdaParamTypeArrow input index depth previousWasColon (fuel + 1) =
      findEmptyLambdaParamTypeArrow input (index + 1) (depth.step .arrow) false fuel := by
  have arrowIsNotColon : (Kind.arrow == Kind.colon) = false := by decide
  simp [findEmptyLambdaParamTypeArrow, emptyLambdaParamTypeArrowAt, nested, previousIsColon, arrow,
    arrowIsNotColon]

end TypeArguments.FFI
