import ParserProofs.WhenExpressionPlans
import ParserProofs.Runtime.ParameterPrefixes

section

/-! ## WhenBranchMerge -/

namespace ParserProofs.Tests.WhenBranchMerge

example : ParserProofs.initializationBranchMask true [true, false, true] = [true, false, true] := by
  decide

example : ParserProofs.initializationBranchMask false [true, false] = [false, false] := by
  decide

example : ParserProofs.includesIncomingState true = false := by
  decide

example : ParserProofs.resultIsUnit false true = true := by
  decide

example : ParserProofs.resultIsUnit true true = false := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, true] = true := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, false] = false := by
  decide

end ParserProofs.Tests.WhenBranchMerge

end

section

/-! ## WhenSubjectContextFunctionType -/

namespace TypeArguments.FFI

private def subjectWithContext (afterContext : List LexToken) : Input :=
  let tokens : List LexToken :=
    [{ kind := .declaration, valKeyword := true },
      { kind := .identifier, identifierLike := true }, { kind := .colon },
      { kind := .context, newline := true }, { kind := .openParen },
      { kind := .identifier }, { kind := .closeParen }] ++ afterContext
  { count := tokens.length, read := fun index => tokens[index]?.getD {} }

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }, { kind := .identifier },
        { kind := .closeParen }]) 0 12 with
    | (.found 11, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .funKeyword }, { kind := .identifier }, { kind := .openParen },
        { kind := .closeParen }, { kind := .assign }]) 0 12 with
    | (.declarationBoundary, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .modifier }, { kind := .openParen }, { kind := .closeParen },
        { kind := .arrow }, { kind := .identifier }, { kind := .assign }]) 0 14 with
    | (.found 12, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .identifier, identifierLike := true }, { kind := .openAngle },
        { kind := .identifier }, { kind := .closeAngle }, { kind := .dot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 18 with
    | (.found 16, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .identifier, identifierLike := true }, { kind := .questionDot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 16 with
    | (.found 13, []) => true
    | _ => false) = true := by decide

example :
    (match whenSubjectPrefixLookahead (subjectWithContext
      [{ kind := .openParen }, { kind := .identifier, identifierLike := true },
        { kind := .openAngle }, { kind := .identifier }, { kind := .closeAngle },
        { kind := .question }, { kind := .closeParen }, { kind := .dot },
        { kind := .openParen }, { kind := .closeParen }, { kind := .arrow },
        { kind := .identifier }, { kind := .assign }]) 0 22 with
    | (.found 19, []) => true
    | _ => false) = true := by decide

end TypeArguments.FFI

end
