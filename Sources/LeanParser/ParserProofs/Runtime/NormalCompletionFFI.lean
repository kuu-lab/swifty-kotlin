import ParserProofs.NormalCompletion

namespace ParserProofs.Runtime.NormalCompletionFFI

open ParserProofs.NormalCompletion

@[extern "kswiftk_lean_normal_completion_ask"]
opaque ask (context : USize) (query : UInt8) (index : USize) : IO Bool

private def queryTag : Query → UInt8
  | .isNothing => 0
  | .returnsThroughLambda => 1
  | .hasLambdaReturnTarget => 2
  | .primary => 3
  | .secondary => 4
  | .tail => 5
  | .alternative => 6
  | .isExhaustive => 7
  | .finallyBody => 8
  | .directBlockReturn => 9
  | .containsBlockReturn => 10
  | .guardedReceiver => 11
  | .hasInlineSignature => 12
  | .inlineBodyCompletes => 13

@[export kswiftk_lean_normal_completion_decide]
def decideFFI (context : USize) (tag : UInt8) (inlined : Bool) (count : USize) : IO UInt64 := do
  let shape : Option Shape := match tag with
    | 0 => some .leaf
    | 1 => some .returnExpr
    | 2 => some .primary
    | 3 => some .pair
    | 4 => some .ifExpr
    | 5 => some .whenExpr
    | 6 => some .tryExpr
    | 7 => some .block
    | 8 => some .indexed
    | 9 => some .call
    | _ => none
  let some shape := shape | return 2
  let completes ← ParserProofs.NormalCompletion.decide shape inlined count.toNat fun query index =>
    ask context (queryTag query) index.toUSize
  return if completes then 1 else 0

end ParserProofs.Runtime.NormalCompletionFFI
