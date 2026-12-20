import ParserProofs.ObjectLiteralPropertyPlan

namespace ParserProofs.Tests

example : planObjectLiteralProperty [0, 15, 0] = {} := by native_decide

example : planObjectLiteralProperty [15, 0, 5, 0, 6, 16, 0, 1, 5, 6, 7] =
    { declarationPosition := 6, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 17, 0, 18, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 275, 0, 20, 0] =
    { declarationPosition := 1, useDeclarationBuilder := true } := by native_decide

example : planObjectLiteralProperty [16, 0, 273, 0, 19, 0, 18, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 5, 0, 19, 0, 6, 20, 0] =
    { declarationPosition := 1 } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 19, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 7] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 5, 1, 5, 6, 7, 6] =
    { declarationPosition := 1, suffixCandidates := [.delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 21, 0, 1, 5, 6, 7, 0] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .delegate 3] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 1, 5, 6, 7, 0, 2, 5, 0, 6, 8, 9] =
    { declarationPosition := 1, suffixCandidates := [.accessors 5, .accessors 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 20, 0, 5, 21, 7, 0, 6, 21, 0] =
    { declarationPosition := 1, suffixCandidates := [.delegate 10] } := by native_decide

example : planObjectLiteralProperty [16, 0, 7, 0, 19, 21, 5, 6] =
    { declarationPosition := 1 } := by native_decide

end ParserProofs.Tests
