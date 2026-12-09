import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

structure WhereClauseDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
  deriving DecidableEq

def WhereClauseDepth.isAtTopLevel (depth : WhereClauseDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def WhereClauseDepth.track (depth : WhereClauseDepth) (kind : Kind) : WhereClauseDepth :=
  match kind with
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

def isWhereClauseBoundBoundary (kind : Kind) : Bool :=
  kind == .comma || kind == .openBrace || kind == .semicolon || kind == .assign

def findWhereClauseStart (input : Input) (index : Nat) (depth : WhereClauseDepth) : Nat → Option Nat
  | 0 => none
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      let nextDepth := depth.track token.kind
      if nextDepth.isAtTopLevel && token.kind == .whereKeyword then some index
      else findWhereClauseStart input (index + 1) nextDepth work
    else none

def scanTopLevelUntil (input : Input) (stop : Kind → Bool) (index : Nat)
    (depth : WhereClauseDepth) : Nat → Nat
  | 0 => index
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      if depth.isAtTopLevel && stop token.kind then index
      else scanTopLevelUntil input stop (index + 1) (depth.track token.kind) work
    else index

structure WhereClauseName where
  index : Nat
  hasColon : Bool

def nextWhereClauseName (input : Input) (index : Nat) : Nat → Option WhereClauseName
  | 0 => none
  | work + 1 =>
    if index < input.count then
      let token := input.get index
      if token.kind == .openBrace || token.kind == .semicolon || token.kind == .assign then none
      else if token.identifierLike then
        some ⟨index, index + 1 < input.count && (input.get (index + 1)).kind == .colon⟩
      else nextWhereClauseName input (index + 1) work
    else none

theorem nextWhereClauseNameStopsAtBody (input : Input) (index work : Nat)
    (boundary : (input.get index).kind = .openBrace ∨ (input.get index).kind = .semicolon ∨
      (input.get index).kind = .assign) :
    nextWhereClauseName input index (work + 1) = none := by
  rcases boundary with brace | semicolon | assign
  · simp [nextWhereClauseName, brace]
  · simp [nextWhereClauseName, semicolon]
  · simp [nextWhereClauseName, assign]

theorem nextWhereClauseNameKeepsMissingColon (input : Input) (index work : Nat)
    (within : index < input.count)
    (notBrace : (input.get index).kind ≠ .openBrace)
    (notSemicolon : (input.get index).kind ≠ .semicolon)
    (notAssign : (input.get index).kind ≠ .assign)
    (name : (input.get index).identifierLike = true)
    (missingColon : (input.get (index + 1)).kind ≠ .colon) :
    nextWhereClauseName input index (work + 1) = some ⟨index, false⟩ := by
  simp [nextWhereClauseName, within, notBrace, notSemicolon, notAssign, name, missingColon]


def whereClauseBoundEnd (input : Input) (index : Nat) (depth : WhereClauseDepth) (work : Nat) : Nat :=
  scanTopLevelUntil input isWhereClauseBoundBoundary index depth work

theorem whereKeywordLeavesDepthUnchanged (depth : WhereClauseDepth) :
    depth.track .whereKeyword = depth := by
  rfl

theorem findWhereClauseStartStopsAtTopLevelWhere
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (whereKeyword : (input.get index).kind = .whereKeyword) :
    findWhereClauseStart input index depth (work + 1) = some index := by
  simp [findWhereClauseStart, within, topLevel, whereKeyword, WhereClauseDepth.track]

theorem findWhereClauseStartSkipsNestedWhere
    (within : index < input.count)
    (nested : (depth.track .whereKeyword).isAtTopLevel = false)
    (whereKeyword : (input.get index).kind = .whereKeyword) :
    findWhereClauseStart input index depth (work + 1) =
      findWhereClauseStart input (index + 1) (depth.track .whereKeyword) work := by
  simp [findWhereClauseStart, within, nested, whereKeyword]

theorem whereClauseBoundEndStopsAtTopLevelBoundary
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (boundary : isWhereClauseBoundBoundary (input.get index).kind = true) :
    whereClauseBoundEnd input index depth (work + 1) = index := by
  simp [whereClauseBoundEnd, scanTopLevelUntil, within, topLevel, boundary]

theorem whereClauseBoundEndIncludesNestedComma
    (within : index < input.count)
    (nested : depth.isAtTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    whereClauseBoundEnd input index depth (work + 1) =
      whereClauseBoundEnd input (index + 1) (depth.track .comma) work := by
  simp [whereClauseBoundEnd, scanTopLevelUntil, within, nested, comma, isWhereClauseBoundBoundary]

theorem whereClauseBoundEndIncludesGenericArgumentComma
    (within : index < input.count)
    (angleDepth : depth.angle > 0)
    (comma : (input.get index).kind = .comma) :
    whereClauseBoundEnd input index depth (work + 1) =
      whereClauseBoundEnd input (index + 1) (depth.track .comma) work := by
  have nested : depth.isAtTopLevel = false := by
    simp [WhereClauseDepth.isAtTopLevel, Nat.ne_of_gt angleDepth]
  exact whereClauseBoundEndIncludesNestedComma within nested comma

end TypeArguments.FFI
