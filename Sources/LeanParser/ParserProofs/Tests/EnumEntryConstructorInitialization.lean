import ParserProofs.EnumEntryConstructorInitialization

namespace ParserProofs.Tests.EnumEntryConstructorInitialization

open ParserProofs

private def parameter (supplied isVararg hasDefault : Bool) : EnumEntryConstructorParameter :=
  { supplied, isVararg, hasDefault }

example : enumEntryConstructorDefaultEvaluationOrder [
    parameter true false false,
    parameter false false true,
    parameter false true false,
    parameter false true true,
    parameter true false true
  ] = [1, 3] := by native_decide

private def suppliedParameters (count : Nat) : List EnumEntryConstructorParameter :=
  List.replicate count (parameter true false false)

example : enumEntryConstructorDefaultEvaluationOrder
    (suppliedParameters 64 ++ [parameter false false true]) = [64] := by native_decide

end ParserProofs.Tests.EnumEntryConstructorInitialization
