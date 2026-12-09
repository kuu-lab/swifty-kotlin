namespace ParserProofs.NormalCompletion

inductive Shape where
  | leaf | returnExpr | primary | pair | ifExpr | whenExpr | tryExpr | block
  | indexed | call
  deriving DecidableEq

inductive Query where
  | isNothing | returnsThroughLambda | hasLambdaReturnTarget | primary | secondary
  | tail | alternative | isExhaustive | finallyBody | directBlockReturn
  | containsBlockReturn | guardedReceiver | hasInlineSignature | inlineBodyCompletes
  deriving DecidableEq, Repr

private def Shape.isStructured : Shape → Bool
  | .ifExpr | .whenExpr | .tryExpr | .block => true
  | _ => false

def decide [Monad m] (shape : Shape) (inlined : Bool) (count : Nat)
    (ask : Query → Nat → m Bool) : m Bool := do
  if inlined && shape == .returnExpr then
    if ← ask .returnsThroughLambda 0 then return false
    if ← ask .hasLambdaReturnTarget 0 then return true
  unless inlined && shape.isStructured do
    if ← ask .isNothing 0 then return false
  match shape with
  | .leaf | .returnExpr => return true
  | .primary => ask .primary 0
  | .pair =>
    if ← ask .primary 0 then ask .secondary 0 else return false
  | .ifExpr =>
    unless ← ask .primary 0 do return false
    if ← ask .secondary 0 then return true
    ask .tail 0
  | .whenExpr =>
    unless ← ask .primary 0 do return false
    unless ← ask .isExhaustive 0 do return true
    for index in [:count] do
      if ← ask .alternative index then return true
    ask .tail 0
  | .tryExpr =>
    unless ← ask .finallyBody 0 do return false
    if ← ask .primary 0 then return true
    for index in [:count] do
      if ← ask .alternative index then return true
    return false
  | .block =>
    for index in [:count] do
      if inlined then
        if ← ask .directBlockReturn index then return true
        if ← ask .containsBlockReturn index then return true
      unless ← ask .alternative index do return false
    ask .tail 0
  | .indexed =>
    if ← ask .guardedReceiver 0 then return ← ask .primary 0
    unless ← ask .primary 0 do return false
    for index in [:count] do
      unless ← ask .alternative index do return false
    ask .tail 0
  | .call =>
    unless ← ask .primary 0 do return false
    for index in [:count] do
      unless ← ask .alternative index do return false
    if ← ask .hasInlineSignature 0 then
      for index in [:count] do
        unless ← ask .inlineBodyCompletes index do return false
    return true

end ParserProofs.NormalCompletion
