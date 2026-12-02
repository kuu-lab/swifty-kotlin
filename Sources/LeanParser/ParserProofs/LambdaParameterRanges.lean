import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

structure LambdaParameterDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq

def LambdaParameterDepth.isTopLevel (depth : LambdaParameterDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def LambdaParameterDepth.step (depth : LambdaParameterDepth) (kind : Kind) : LambdaParameterDepth :=
  match kind with
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | _ => depth

def isLambdaParameterBoundary (kind : Kind) (depth : LambdaParameterDepth) : Bool :=
  kind == .comma && depth.isTopLevel

def rawLambdaParameterRanges (input : Input) (index segmentStart : Nat)
    (depth : LambdaParameterDepth) : Nat → List (Nat × Nat)
  | 0 => [(segmentStart, index)]
  | fuel + 1 =>
    let token := input.get index
    if isLambdaParameterBoundary token.kind depth then
      (segmentStart, index) :: rawLambdaParameterRanges input (index + 1) (index + 1) {} fuel
    else
      rawLambdaParameterRanges input (index + 1) segmentStart (depth.step token.kind) fuel

def lambdaParameterRanges (input : Input) (preserveEmpty : Bool) : List (Nat × Nat) :=
  if input.count == 0 then [] else
    let ranges := rawLambdaParameterRanges input 0 0 {} input.count
    if preserveEmpty then ranges else ranges.filter fun (start, finish) => start < finish

theorem lambdaParameterRangesPreservesEmptyPolicy (input : Input) :
    lambdaParameterRanges input false =
      (lambdaParameterRanges input true).filter fun (start, finish) => start < finish := by
  by_cases empty : input.count = 0
  · simp [lambdaParameterRanges, empty]
  · simp [lambdaParameterRanges, empty]

theorem lambdaParameterBoundaryIffTopLevel (kind : Kind) (depth : LambdaParameterDepth) :
    isLambdaParameterBoundary kind depth = true ↔
      kind = .comma ∧ depth.angle = 0 ∧ depth.paren = 0 ∧ depth.bracket = 0 ∧ depth.brace = 0 := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, and_assoc]

theorem commaInsideTypeArgumentsDoesNotSplit (depth : LambdaParameterDepth)
    (nested : depth.angle > 0) :
    isLambdaParameterBoundary .comma depth = false := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, Nat.ne_of_gt nested]

theorem commaInsideFunctionTypeDoesNotSplit (depth : LambdaParameterDepth)
    (nested : depth.paren > 0) :
    isLambdaParameterBoundary .comma depth = false := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, Nat.ne_of_gt nested]

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := (kinds[index]?).getD .eof }⟩

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) true =
    [(0, 0), (1, 2), (3, 3), (4, 4)] := by
  decide

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) false =
    [(1, 2)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.identifier, .colon, .identifier, .openAngle, .identifier, .comma,
      .identifier, .closeAngle, .comma, .identifier]) true = [(0, 8), (9, 10)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.openParen, .identifier, .comma, .identifier, .closeParen, .comma,
      .identifier]) true = [(0, 5), (6, 7)] := by
  decide

end TypeArguments.FFI
