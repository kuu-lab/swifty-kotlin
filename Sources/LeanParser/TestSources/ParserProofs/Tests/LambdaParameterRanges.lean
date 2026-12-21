import ParserProofs.LambdaParameters

namespace ParserProofs.Tests.LambdaParameterRanges

open TypeArguments.FFI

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

end ParserProofs.Tests.LambdaParameterRanges
