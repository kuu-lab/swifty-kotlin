import ParserProofs.NormalCompletion

namespace ParserProofs.Tests.NormalCompletion

open ParserProofs.NormalCompletion

private abbrev Probe := Query × Nat

private def trace (shape : Shape) (inlined : Bool) (count : Nat) (yes : List Probe) :
    Bool × List Probe :=
  (ParserProofs.NormalCompletion.decide shape inlined count fun query index =>
    (modifyGet fun visited => (yes.contains (query, index), visited ++ [(query, index)])) :
      StateM (List Probe) Bool).run []

example : trace .ifExpr false 0 [] = (false, [(.isNothing, 0), (.primary, 0)]) := by native_decide

example : trace .ifExpr false 0 [(.primary, 0), (.secondary, 0)] =
    (true, [(.isNothing, 0), (.primary, 0), (.secondary, 0)]) := by native_decide

example : trace .whenExpr false 2 [(.primary, 0)] =
    (true, [(.isNothing, 0), (.primary, 0), (.isExhaustive, 0)]) := by native_decide

example : trace .whenExpr false 3 [(.primary, 0), (.isExhaustive, 0), (.alternative, 1)] =
    (true, [(.isNothing, 0), (.primary, 0), (.isExhaustive, 0), (.alternative, 0),
      (.alternative, 1)]) := by native_decide

example : trace .tryExpr false 2 [(.primary, 0), (.alternative, 0)] =
    (false, [(.isNothing, 0), (.finallyBody, 0)]) := by native_decide

example : trace .tryExpr false 2 [(.finallyBody, 0), (.primary, 0)] =
    (true, [(.isNothing, 0), (.finallyBody, 0), (.primary, 0)]) := by native_decide

example : trace .tryExpr true 2 [(.finallyBody, 0), (.alternative, 0), (.isNothing, 0)] =
    (true, [(.finallyBody, 0), (.primary, 0), (.alternative, 0)]) := by native_decide

example : trace .block true 2 [(.containsBlockReturn, 1), (.alternative, 0)] =
    (true, [(.directBlockReturn, 0), (.containsBlockReturn, 0), (.alternative, 0),
      (.directBlockReturn, 1), (.containsBlockReturn, 1)]) := by native_decide

example : trace .block true 2 [(.containsBlockReturn, 1)] =
    (false, [(.directBlockReturn, 0), (.containsBlockReturn, 0), (.alternative, 0)]) := by native_decide

example : trace .returnExpr true 0 [(.returnsThroughLambda, 0), (.hasLambdaReturnTarget, 0)] =
    (false, [(.returnsThroughLambda, 0)]) := by native_decide

example : trace .returnExpr true 0 [(.hasLambdaReturnTarget, 0), (.isNothing, 0)] =
    (true, [(.returnsThroughLambda, 0), (.hasLambdaReturnTarget, 0)]) := by native_decide

example : trace .indexed false 2 [(.guardedReceiver, 0), (.primary, 0)] =
    (true, [(.isNothing, 0), (.guardedReceiver, 0), (.primary, 0)]) := by native_decide

example : trace .call false 2 [(.primary, 0), (.alternative, 0)] =
    (false, [(.isNothing, 0), (.primary, 0), (.alternative, 0), (.alternative, 1)]) := by native_decide

example : trace .call false 2 [(.primary, 0), (.alternative, 0), (.alternative, 1),
      (.hasInlineSignature, 0)] =
    (false, [(.isNothing, 0), (.primary, 0), (.alternative, 0), (.alternative, 1),
      (.hasInlineSignature, 0), (.inlineBodyCompletes, 0)]) := by native_decide

end ParserProofs.Tests.NormalCompletion
