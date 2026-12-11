namespace ParserProofs

structure EnumEntryConstructorParameter where
  supplied : Bool
  isVararg : Bool
  hasDefault : Bool
  deriving Repr, DecidableEq

def enumEntryConstructorDefaultEvaluationOrder
    (parameters : List EnumEntryConstructorParameter) : List Nat :=
  (List.range parameters.length).filter fun index =>
    match parameters[index]? with
    | some parameter => !parameter.supplied && (!parameter.isVararg || parameter.hasDefault)
    | none => false

end ParserProofs
