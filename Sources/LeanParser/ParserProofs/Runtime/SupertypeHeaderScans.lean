import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

inductive SupertypeHeaderMode where
  | classDeclaration
  | anonymousObject
  deriving DecidableEq

inductive SupertypeHeaderStop where
  | body
  | comma
  | semicolon
  | whereClause
  | closeParen
  | closeBrace
  | eof
  deriving DecidableEq

structure SupertypeHeaderResult where
  stop : SupertypeHeaderStop
  endIndex : Nat
  deriving DecidableEq

structure SupertypeHeaderDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0

def SupertypeHeaderDepth.isTopLevel (depth : SupertypeHeaderDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def SupertypeHeaderDepth.hasNestedGroups (depth : SupertypeHeaderDepth) : Bool :=
  depth.paren > 0 || depth.bracket > 0 || depth.brace > 0

def SupertypeHeaderDepth.step (depth : SupertypeHeaderDepth) (mode : SupertypeHeaderMode)
    (kind : Kind) : SupertypeHeaderDepth :=
  if mode == .anonymousObject && depth.hasNestedGroups &&
      (kind == .openAngle || kind == .closeAngle) then depth
  else match kind with
    | .openAngle => { depth with angle := depth.angle + 1 }
    | .closeAngle => { depth with angle := depth.angle - 1 }
    | .openParen => { depth with paren := depth.paren + 1 }
    | .closeParen => { depth with paren := depth.paren - 1 }
    | .openBracket => { depth with bracket := depth.bracket + 1 }
    | .closeBracket => { depth with bracket := depth.bracket - 1 }
    | .openBrace => { depth with brace := depth.brace + 1 }
    | .closeBrace => { depth with brace := depth.brace - 1 }
    | _ => depth

structure DelegateBraceState where
  sawBy : Bool := false
  objectPendingBody : Bool := false
  previous : Kind := .nonToken
  parenFollowsControlKeyword : List Bool := []
  closedParenFollowsControlKeyword : Bool := false

def isBraceBodiedControlKeyword (kind : Kind) : Bool :=
  kind == .whenKeyword || kind == .ifKeyword || kind == .catchKeyword ||
    kind == .forKeyword || kind == .whileKeyword

def DelegateBraceState.note (state : DelegateBraceState) (kind : Kind) (atTopLevel : Bool) :
    DelegateBraceState := Id.run do
  let mut next := state
  if atTopLevel then
    if kind == .byKeyword then
      next := { next with sawBy := true }
    else if kind == .comma && !state.objectPendingBody then
      next := { next with sawBy := false }
    if next.sawBy && kind == .objectKeyword then
      next := { next with objectPendingBody := true }
    if next.objectPendingBody && kind == .openBrace then
      next := { next with objectPendingBody := false }
  if next.sawBy then
    if kind == .openParen then
      next := { next with
        parenFollowsControlKeyword := isBraceBodiedControlKeyword state.previous ::
          next.parenFollowsControlKeyword
      }
    else if kind == .closeParen then
      match next.parenFollowsControlKeyword with
      | [] => next := { next with closedParenFollowsControlKeyword := false }
      | closed :: rest => next := { next with
          parenFollowsControlKeyword := rest
          closedParenFollowsControlKeyword := closed
        }
  next := { next with previous := kind }
  return next

def DelegateBraceState.commaEndsSupertypeEntry (state : DelegateBraceState) : Bool :=
  !state.objectPendingBody

def DelegateBraceState.braceContinuesDelegateExpression (state : DelegateBraceState) : Bool :=
  if !state.sawBy then false
  else if state.objectPendingBody then true
  else match state.previous with
    | .byKeyword | .whenKeyword | .ifKeyword | .elseKeyword | .tryKeyword | .finallyKeyword
    | .doKeyword | .objectKeyword => true
    | .closeParen => state.closedParenFollowsControlKeyword
    | _ => false

inductive SupertypeHeaderStep where
  | stop (result : SupertypeHeaderResult)
  | advance (depth : SupertypeHeaderDepth) (delegate : DelegateBraceState)

def supertypeHeaderStep (input : Input) (mode : SupertypeHeaderMode) (index limit : Nat)
    (depth : SupertypeHeaderDepth) (delegate : DelegateBraceState) : SupertypeHeaderStep :=
  if index >= limit then .stop ⟨.eof, index⟩
  else
    let token := input.get index
    let kind := token.kind
    let atTopLevel := depth.isTopLevel
    if kind == .eof then .stop ⟨.eof, index⟩
    else if atTopLevel && kind == .openBrace && !delegate.braceContinuesDelegateExpression then
      .stop ⟨.body, index⟩
    else if atTopLevel && kind == .semicolon then .stop ⟨.semicolon, index⟩
    else if atTopLevel && mode == .classDeclaration && kind == .whereKeyword then
      .stop ⟨.whereClause, index⟩
    else if atTopLevel && kind == .comma && delegate.commaEndsSupertypeEntry then
      .stop ⟨.comma, index⟩
    else if atTopLevel && mode == .anonymousObject && kind == .closeParen then
      .stop ⟨.closeParen, index⟩
    else if atTopLevel && mode == .anonymousObject && kind == .closeBrace then
      .stop ⟨.closeBrace, index⟩
    else
      .advance (depth.step mode kind) (delegate.note kind atTopLevel)

def scanSupertypeHeaderFrom (input : Input) (mode : SupertypeHeaderMode) (index limit : Nat)
    (depth : SupertypeHeaderDepth) (delegate : DelegateBraceState) : Nat → SupertypeHeaderResult
  | 0 => ⟨.eof, index⟩
  | fuel + 1 =>
    match supertypeHeaderStep input mode index limit depth delegate with
    | .stop result => result
    | .advance nextDepth nextDelegate =>
      scanSupertypeHeaderFrom input mode (index + 1) limit nextDepth nextDelegate fuel
termination_by structural fuel => fuel

def scanSupertypeHeaderEntry (input : Input) (mode : SupertypeHeaderMode)
    (start limit : Nat) : SupertypeHeaderResult :=
  scanSupertypeHeaderFrom input mode start limit {} {} (limit - start + 1)

def findSupertypeDelegateIndexFrom (input : Input) (mode : SupertypeHeaderMode)
    (index limit : Nat) (depth : SupertypeHeaderDepth) (delegate : DelegateBraceState) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if index >= limit then none
    else
      let token := input.get index
      let atTopLevel := depth.isTopLevel
      if atTopLevel && token.kind == .byKeyword then some index
      else
        findSupertypeDelegateIndexFrom input mode (index + 1) limit
          (depth.step mode token.kind) (delegate.note token.kind atTopLevel) fuel
termination_by structural fuel => fuel

def findSupertypeDelegateIndex (input : Input) (mode : SupertypeHeaderMode)
    (start limit : Nat) : Option Nat :=
  findSupertypeDelegateIndexFrom input mode start limit {} {} (limit - start + 1)

theorem supertypeHeaderStopsAtTopLevelBody
    (beforeLimit : index < limit)
    (topLevel : depth.isTopLevel = true)
    (notDelegate : delegate.braceContinuesDelegateExpression = false)
    (body : (input.get index).kind = .openBrace) :
    supertypeHeaderStep input mode index limit depth delegate =
      .stop ⟨.body, index⟩ := by
  unfold supertypeHeaderStep
  simp_all

theorem supertypeHeaderPreservesNestedComma
    (beforeLimit : index < limit)
    (nested : depth.isTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    ∃ nextDepth nextDelegate,
      supertypeHeaderStep input mode index limit depth delegate = .advance nextDepth nextDelegate := by
  refine ⟨depth.step mode .comma, delegate.note .comma false, ?_⟩
  simp [supertypeHeaderStep, Nat.not_le_of_gt beforeLimit, nested, comma]

theorem supertypeHeaderPreservesNestedBrace
    (beforeLimit : index < limit)
    (nested : depth.isTopLevel = false)
    (brace : (input.get index).kind = .openBrace) :
    ∃ nextDepth nextDelegate,
      supertypeHeaderStep input mode index limit depth delegate = .advance nextDepth nextDelegate := by
  refine ⟨depth.step mode .openBrace, delegate.note .openBrace false, ?_⟩
  simp [supertypeHeaderStep, Nat.not_le_of_gt beforeLimit, nested, brace]

theorem supertypeHeaderConsumesDelegateObjectBody
    (beforeLimit : index < limit)
    (topLevel : depth.isTopLevel = true)
    (brace : (input.get index).kind = .openBrace)
    (delegateBody : delegate.braceContinuesDelegateExpression = true) :
    ∃ nextDepth nextDelegate,
      supertypeHeaderStep input mode index limit depth delegate = .advance nextDepth nextDelegate := by
  refine ⟨depth.step mode .openBrace, delegate.note .openBrace true, ?_⟩
  simp [supertypeHeaderStep, Nat.not_le_of_gt beforeLimit, topLevel, brace, delegateBody]

end TypeArguments.FFI
