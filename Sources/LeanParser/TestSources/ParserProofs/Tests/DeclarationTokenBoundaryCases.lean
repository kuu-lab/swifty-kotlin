import ParserProofs.Runtime.DeclarationPrefixes
import ParserProofs.Runtime.GenuineDeclarations
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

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
