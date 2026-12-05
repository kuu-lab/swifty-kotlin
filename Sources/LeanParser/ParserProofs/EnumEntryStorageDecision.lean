set_option warningAsError true

namespace ParserProofs.EnumEntryStorageDecision

inductive ExpressionKind where
  | other
  | literal
  | unary
  deriving DecidableEq, Repr

structure Input where
  hasVararg : Bool
  hasMutableStoredProperty : Bool
  hasNonPrimaryConstructorBinding : Bool
  hasClassInitBlock : Bool
  hasEntryInitBlock : Bool
  hasEnumBodyStoredProperty : Bool
  hasEntryBodyProperty : Bool
  hasEntryBodyGetter : Bool
  expressionShapes : List (List ExpressionKind)
  deriving Repr

def isPureLiteralExpr : List ExpressionKind → Bool
  | [] => false
  | .unary :: rest => isPureLiteralExpr rest
  | [.literal] => true
  | _ => false

def needsStorage (input : Input) : Bool :=
  input.hasVararg
    || input.hasMutableStoredProperty
    || input.hasNonPrimaryConstructorBinding
    || input.hasClassInitBlock
    || input.hasEntryInitBlock
    || input.hasEnumBodyStoredProperty
    || input.hasEntryBodyProperty
    || input.hasEntryBodyGetter
    || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)

def emptyInput : Input := {
  hasVararg := false
  hasMutableStoredProperty := false
  hasNonPrimaryConstructorBinding := false
  hasClassInitBlock := false
  hasEntryInitBlock := false
  hasEnumBodyStoredProperty := false
  hasEntryBodyProperty := false
  hasEntryBodyGetter := false
  expressionShapes := []
}

theorem literal_shapes_keep_fast_path :
    needsStorage { emptyInput with
      expressionShapes := [[.literal], [.unary, .unary, .literal]]
    } = false := by decide

theorem nonliteral_default_requires_storage :
    needsStorage { emptyInput with expressionShapes := [[.unary, .other]] } = true := by decide

theorem mutable_property_requires_storage :
    needsStorage { emptyInput with hasMutableStoredProperty := true } = true := by decide

theorem vararg_requires_storage :
    needsStorage { emptyInput with hasVararg := true } = true := by decide

theorem all_storage_reasons_are_preserved (input : Input) :
    needsStorage input =
      (input.hasVararg
        || input.hasMutableStoredProperty
        || input.hasNonPrimaryConstructorBinding
        || input.hasClassInitBlock
        || input.hasEntryInitBlock
        || input.hasEnumBodyStoredProperty
        || input.hasEntryBodyProperty
        || input.hasEntryBodyGetter
        || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)) := by
  rfl

end ParserProofs.EnumEntryStorageDecision
