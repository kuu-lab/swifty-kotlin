import ParserProofs.LambdaArrowSelection

set_option warningAsError true

namespace ParserProofs.LambdaArrowSelection.Tests

open TypeArguments.FFI
open ParserProofs.LambdaArrowSelection

def inputFromKinds (kinds : List Kind) : Input :=
  { count := kinds.length
    read := fun index => { kind := kinds[index]?.getD .eof } }

def validAt (indices : List Nat) (index : Nat) : Bool :=
  indices.contains index

theorem nestedArrowIsNotScannedAsCandidate :
    scanLambdaArrowCandidates
      (inputFromKinds [.identifier, .openParen, .identifier, .arrow, .closeParen, .arrow, .identifier])
      = [5] := by
  decide

theorem laterValidLambdaArrowWins :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .arrow, .identifier, .asKeyword, .openParen, .identifier,
        .closeParen, .arrow, .identifier])
      (validAt [1]) = some 1 := by
  decide

theorem invalidLaterCastArrowDoesNotWin :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .arrow, .identifier, .asKeyword, .identifier,
        .arrow, .identifier])
      (validAt [1]) = some 1 := by
  decide

theorem bodyCastArrowIsRejectedWhenHeadIsInvalid :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .asKeyword, .identifier, .arrow, .identifier])
      (validAt []) = none := by
  decide

theorem functionTypeParameterPrefixCanUseLaterArrow :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .colon, .identifier, .dot, .openParen, .closeParen,
        .arrow, .identifier, .arrow, .identifier])
      (validAt [8]) = some 8 := by
  decide

end ParserProofs.LambdaArrowSelection.Tests
