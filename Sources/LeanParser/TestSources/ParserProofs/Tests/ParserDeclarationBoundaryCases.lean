import ParserProofs.Runtime.DeclarationPrefixes
import ParserProofs.Runtime.DeclarationDispatch
import ParserProofs.Runtime.FrontendControlFlowRuntime
import ParserProofs.Runtime.GenuineDeclarations
import ParserProofs.Runtime.StatementBoundaries
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section

/-! ## LeadingPrefixBudget -/

namespace TypeArguments.FFI

private def prefixFollowedBy (kind : Kind) : Input :=
  { count := 2, read := fun
    | 0 => { kind := .modifier }
    | 1 => { kind }
    | _ => {} }

example : scanLeadingPrefix (prefixFollowedBy .funKeyword) .declaration 0 1 =
    some ⟨.closed, 1⟩ := rfl

example : scanLeadingPrefix (prefixFollowedBy .eof) .declaration 0 1 =
    some ⟨.eof, 1⟩ := rfl

example : scanLeadingPrefix (prefixFollowedBy .modifier) .declaration 0 1 = none := rfl

end TypeArguments.FFI

end

section

/-! ## GenuineDeclarationTokenKinds -/

namespace TypeArguments.FFI

private def declarationTokens (tokens : List LexToken) : Input :=
  { count := tokens.length, read := fun index => tokens[index]?.getD {} }

private def nestedParameter := declarationTokens [
  { kind := .identifier, identifierLike := true }, { kind := .colon },
  { kind := .identifier }, { kind := .openAngle }, { kind := .identifier },
  { kind := .comma }, { kind := .identifier }, { kind := .closeAngle },
  { kind := .assign }, { kind := .identifier }, { kind := .openParen },
  { kind := .identifier }, { kind := .comma }, { kind := .identifier },
  { kind := .closeParen }, { kind := .comma }
]

#guard FunctionParameterBoundaries.nextBoundary nestedParameter 0 nestedParameter.count ==
  some ⟨15, 2, true⟩

#guard FunctionParameterBoundaries.defaultValueSeparator (declarationTokens
    [{ kind := .at }, { kind := .identifier }, { kind := .openParen }, { kind := .identifier },
      { kind := .assign }, { kind := .identifier }, { kind := .closeParen },
      { kind := .identifier }, { kind := .assign }, { kind := .identifier }]) 0 10 == some 8

private def accessorTokens := declarationTokens [
  { kind := .openParen }, { kind := .identifier }, { kind := .closeParen },
  { kind := .closeParen }, { kind := .assign }
]

#guard accessorParameterEnd accessorTokens 0 1 4 == some 4
#guard accessorParameterEnd accessorTokens 0 1 3 == none
#guard accessorParameterEnd (declarationTokens [{ kind := .eof }, { kind := .closeParen }]) 0 1 2 == none

#guard findWhereClauseStart (declarationTokens [
  { kind := .openAngle }, { kind := .whereKeyword }, { kind := .closeAngle },
  { kind := .whereKeyword }]) 0 {} 4 == some 3

#guard whereClauseBoundEnd (declarationTokens [
  { kind := .openAngle }, { kind := .openParen }, { kind := .comma }, { kind := .closeParen },
  { kind := .comma }, { kind := .closeAngle }, { kind := .comma }]) 0 {} 7 == 6

example : (genuineDeclarationAt (declarationTokens
    [{ kind := .modifier, valueModifier := true }, { kind := .classKeyword },
      { kind := .identifier }]) 0 4).verdict = .declaration := rfl

example : (genuineDeclarationAt (declarationTokens
    [{ kind := .enumKeyword }, { kind := .classKeyword }, { kind := .identifier }]) 0 4).verdict =
    .declaration := rfl

example : (genuineDeclarationAt (declarationTokens
    [{ kind := .companionKeyword }, { kind := .objectKeyword }]) 0 4).verdict = .declaration := rfl

example : (genuineDeclarationAt (declarationTokens
    [{ kind := .companionKeyword }, { kind := .openParen }]) 0 4).verdict = .notDeclaration := rfl

end TypeArguments.FFI

end

section

/-! ## ModifierContextBoundary -/

namespace TypeArguments.FFI

private def modifierContext (follower : Kind) : Input :=
  { count := 3
    read := fun
      | 0 => { kind := .modifier }
      | 1 => { kind := .context }
      | 2 => { kind := follower }
      | _ => {} }

example : (modifierDeclarationAt (modifierContext .colon) 0 2).1 = false := by decide

example : (modifierDeclarationAt (modifierContext .openParen) 0 2).1 = true := by decide

end TypeArguments.FFI

end

section

/-! ## TypeArgumentDeclarationBoundary -/

namespace TypeArguments.FFI

private def recoveryInput (leading : List LexToken) (declaration : List LexToken) : Input :=
  let tokens := leading ++ declaration
  ⟨tokens.length, fun index => tokens[index]?.getD {}⟩

private def byAfterBlock (newline : Bool) : Input :=
  recoveryInput [{ kind := .byKeyword, newline }] [{ kind := .openParen }]

#guard !continuesAfterBlock (byAfterBlock true) 0 false
#guard !continuesAfterBlock (byAfterBlock true) 0 true
#guard continuesAfterBlock (byAfterBlock false) 0 false
#guard continuesExpressionAfterNewline .byKeyword

private def stopsBeforeDeclaration (tokens : List LexToken) : Bool :=
  let leading : List LexToken := [{ kind := .openAngle }, { kind := .identifier }]
  let input := recoveryInput leading tokens
  let (projected, _) := projectThroughStop input 8 1 0 [.openAngle] {} (input.count + 1)
  match TypeArguments.parse projected with
  | ⟨.recovery, [.boundary]⟩ => projected.length == leading.length + 1
  | _ => false

#guard
    ([
      [{ kind := .classKeyword, newline := true }, { kind := .identifier }],
      [{ kind := .modifier, newline := true }, { kind := .classKeyword }, { kind := .identifier }]
    ] : List (List LexToken)).all stopsBeforeDeclaration == true

end TypeArguments.FFI

end
end

section
namespace ParserProofs.Tests.ParserBoundaryScalars

open ParserProofs.Runtime

example (kind : UInt8) :
    (ParserBeforeNewline.run ⟨kind⟩).continues =
      TypeArguments.FFI.continuesBeforeNewlineFrom kind := rfl

example (kind : UInt8) :
    (ParserSplitOnNewline.run ⟨kind⟩).splits =
      TypeArguments.FFI.shouldSplitOnNewlineFrom kind := rfl

example (kind inBlock newline : UInt8) :
    (ParserStatementStop.run ⟨kind, inBlock, newline⟩).stops =
      TypeArguments.FFI.shouldStopStatementFrom kind inBlock newline := rfl

example (kind : UInt8) :
    (ParserControlFlowBody.run ⟨kind⟩).dispatch =
      TypeArguments.FFI.dispatchControlFlowBodyFrom kind := rfl

end ParserProofs.Tests.ParserBoundaryScalars
end

section

namespace TypeArguments.FFI

private def reverseContextTail (kinds : List Kind) : Input :=
  { count := kinds.length, read := fun index => { kind := kinds[index]?.getD .eof } }

-- Empty calls end at a newline; named contextual clauses still continue.
example : endsWithContextClause (reverseContextTail [.closeParen, .openParen, .context]) 0 = false := by decide
example : endsWithContextClause (reverseContextTail [.closeParen, .identifier, .openParen, .context]) 0 = true := by decide
example : endsWithContextClause (reverseContextTail [.closeParen, .identifier, .openParen, .context, .dot]) 0 = false := by decide
example : endsWithContextClause (reverseContextTail [.closeParen, .identifier, .openParen, .context, .questionDot]) 0 = false := by decide
example : endsWithContextClause (reverseContextTail [.closeParen, .closeParen, .openParen, .openParen, .context]) 0 = true := by decide

end TypeArguments.FFI

end
