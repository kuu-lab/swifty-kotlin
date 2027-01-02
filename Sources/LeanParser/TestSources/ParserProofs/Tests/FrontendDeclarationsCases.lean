import ParserProofs.Runtime.FrontendDeclarationsRuntime
import ParserProofs.FrontendDeclarations
import ParserProofs.StatementAndDeclarationShapePlans

section

/-! ## ASTModifiers -/

namespace ParserProofs.Tests.ASTModifiers

open ParserProofs.ASTModifiers

example : plan (.local false) [.private, .private, .lateinit, .lateinit] =
    [⟨0, .localInapplicable⟩, ⟨1, .repeated⟩, ⟨2, .immutableLateinit⟩, ⟨3, .repeated⟩] := by
  decide

example : plan (.local true) [.lateinit, .lateinit] = [⟨1, .repeated⟩] := by decide

example : plan (.parameter .function) [.private, .protected, .val, .private, .internal] =
    [⟨2, .valVar⟩, ⟨3, .repeated⟩, ⟨0, .parameterInapplicable⟩, ⟨1, .conflict 0⟩,
      ⟨4, .conflict 0⟩] := by
  decide

example : plan (.parameter .primaryProperty) [.private, .abstract, .open, .val] =
    [⟨0, .conflict 1⟩, ⟨1, .abstractProperty⟩, ⟨1, .conflict 0⟩, ⟨2, .conflict 0⟩] := by
  decide

example : plan (.parameter .primaryParameter) [.«public», .vararg] =
    [⟨0, .parameterInapplicable⟩] := by decide

example : plan (.parameter .inlineFunction) [.crossinline, .noinline] =
    [⟨0, .conflict 1⟩, ⟨1, .conflict 0⟩] := by decide

example : plan (.parameter .setter) [.vararg, .noinline, .var, .crossinline] =
    [⟨2, .valVar⟩, ⟨0, .setterVararg⟩, ⟨1, .inlineOnly⟩, ⟨1, .conflict 3⟩, ⟨3, .conflict 1⟩] := by
  decide

example : plan (.parameter .secondaryConstructor) [.var, .noinline, .vararg] =
    [⟨0, .valVar⟩, ⟨1, .inlineOnly⟩] := by decide

example : plan .localInterface
    [.funModifier, .«public», .open, .abstract, .sealed, .expect, .actual, .val, .var] = [] := by decide

example : plan .localInterface [.private, .external, .open, .inner, .internal, .protected, .private] =
    [⟨0, .localInterfaceFunctionInapplicable⟩, ⟨1, .localInterfaceClassInapplicable⟩,
      ⟨3, .localInterfaceInapplicable⟩, ⟨4, .localInterfaceFunctionInapplicable⟩,
      ⟨5, .localInterfaceFunctionInapplicable⟩, ⟨6, .localInterfaceFunctionInapplicable⟩] := by
  decide

end ParserProofs.Tests.ASTModifiers

end

section

/-! ## ContextParamsScan -/

namespace ParserProofs.Tests

open ParserProofs

-- `context(T)` — single segment, close at 3.
example : cpScan [1, 2, 0, 3] = .success [] 3 := by decide

-- `context(T, U)` — comma at 3, close at 5.
example : cpScan [1, 2, 0, 4, 0, 3] = .success [3] 5 := by decide

-- Missing context keyword fails.
example : cpScan [2, 0, 3] = .failure := by decide

-- Missing open paren fails.
example : cpScan [1, 0, 3] = .failure := by decide

-- `context()` — empty final segment fails.
example : cpScan [1, 2, 3] = .failure := by decide

-- `context(T,)` — retain the trailing comma and the close position.
example : cpScan [1, 2, 0, 4, 3] = .success [3] 4 := by decide
example : cpScan [1, 2, 0, 4, 0, 4, 3] = .success [3, 5] 6 := by decide
example : cpScan [1, 2, 2, 0, 4, 0, 3, 4, 3] = .success [7] 8 := by decide

-- Empty leading or doubled trailing segments still fail.
example : cpScan [1, 2, 4, 0, 3] = .failure := by decide
example : cpScan [1, 2, 0, 4, 4, 3] = .failure := by decide

-- `context(T,,U)` — empty middle segment fails.
example : cpScan [1, 2, 0, 4, 4, 0, 3] = .failure := by decide

-- Nested parens: comma inside is not a boundary.
example : cpScan [1, 2, 2, 0, 4, 0, 3, 3] = .success [] 7 := by decide

-- Comma inside brackets is not a boundary.
example : cpScan [1, 2, 5, 0, 4, 6, 3] = .success [] 6 := by decide

-- Comma inside braces is not a boundary.
example : cpScan [1, 2, 7, 4, 8, 3] = .failure ∨ cpScan [1, 2, 7, 4, 8, 3] = .success [] 5 := by
  decide

-- Generic commas are internal; only context-type separators survive.
example : cpScan [1, 2, 0, 11, 0, 4, 0, 12, 3] = .success [] 8 := by decide
example : cpScan [1, 2, 0, 11, 0, 4, 0, 11, 0, 12, 12, 4, 0, 3] =
    .success [11] 13 := by decide
example : cpScan [1, 2, 0, 11, 0, 4, 12, 4, 3] = .success [7] 8 := by decide
-- Angle comparisons inside grouped annotation expressions do not change depth.
example : cpScan [1, 2, 2, 0, 11, 0, 3, 0, 11, 0, 4, 0, 12, 4, 0, 3] =
    .success [13] 15 := by decide
example : cpScan [1, 2, 0, 11, 5, 0, 12, 0, 6, 0, 4, 0, 12, 4, 0, 3] =
    .success [13] 15 := by decide
example : cpScan [1, 2, 0, 0, 11, 0, 4, 0, 12, 2, 0, 12, 0, 3, 0, 11, 0, 4, 0, 12, 4, 0, 3] =
    .success [20] 22 := by decide
example : cpScan [1, 2, 0, 11, 0, 4, 0, 3] = .failure := by decide
example : cpScan [1, 2, 0, 11, 0, 4, 0, 12, 4, 4, 0, 3] = .failure := by decide

-- EOF before close fails.
example : cpScan [1, 2, 0, 4, 0] = .failure := by decide

-- Multiple params.
example : cpScan [1, 2, 0, 4, 0, 4, 0, 3] = .success [3, 5] 7 := by decide

end ParserProofs.Tests

end

section

/-! ## ExplicitTypeArgsScan -/

namespace ParserProofs.Tests

open ParserProofs

def t (cls width : Nat) : Nat × Nat := (cls, width)

-- `f<T>` — single type of width 1, close at 2.
example : etScan [t 1 0, t 0 1, t 2 0] = .success 3 [1] := by decide

-- `f<T, U>` — two types.
example : etScan [t 1 0, t 0 1, t 3 0, t 0 1, t 2 0] = .success 5 [1, 3] := by decide

-- `<>` empty list rejected.
example : etScan [t 1 0, t 2 0] = .failure := by decide

-- trailing comma `f<T,>` accepted.
example : etScan [t 1 0, t 0 1, t 3 0, t 2 0] = .success 4 [1] := by decide

-- EOF after `<` fails.
example : etScan [t 1 0] = .failure := by decide

-- EOF after type fails.
example : etScan [t 1 0, t 0 1] = .failure := by decide

-- failed type parse (width 0) fails.
example : etScan [t 1 0, t 0 0, t 2 0] = .failure := by decide

-- missing comma between types fails.
example : etScan [t 1 0, t 0 1, t 0 1, t 2 0] = .failure := by decide

-- multi-width type (e.g. `List<Int>` width 5).
example : etScan [t 1 0, t 0 5, t 0 0, t 0 0, t 0 0, t 0 0, t 2 0] = .success 7 [1] := by decide

-- no leading `<` fails.
example : etScan [t 0 1, t 2 0] = .failure := by decide

-- EOF after comma fails.
example : etScan [t 1 0, t 0 1, t 3 0] = .failure := by decide

-- `f<T,U,V>` three types.
example : etScan [t 1 0, t 0 1, t 3 0, t 0 1, t 3 0, t 0 1, t 2 0] = .success 7 [1, 3, 5] := by decide

end ParserProofs.Tests

end

namespace ParserProofs.Tests.LocalDeclarationTails

open TypeArguments.FFI
open ParserProofs.GeneratedEnumCodes

private def localInput (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := kinds[index]?.getD .eof }⟩

example : scanLocalDeclarationTail (localInput
    [.colon, .identifier, .openAngle, .openParen, .identifier, .colon, .identifier,
      .closeParen, .identifier, .openAngle, .identifier, .closeAngle, .closeAngle, .byKeyword]) =
    ⟨some ⟨1, 13, 13⟩, some ⟨13, true⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .semicolon, .assign]) =
    ⟨some ⟨1, 1, 1⟩, some ⟨2, false⟩⟩ := by decide

example : scanLocalDeclarationTail (localInput [.colon, .openAngle, .assign]) =
    ⟨some ⟨1, 3, 0⟩, none⟩ := by decide

example : scanLocalDeclarationTail (localInput [.byKeyword, .colon, .assign]) =
    ⟨some ⟨2, 2, 2⟩, some ⟨0, true⟩⟩ := by decide

private def localHeaderInput (tokens : List (Kind × Bool)) : Input :=
  ⟨tokens.length, fun index =>
    let (kind, identifierLike) := tokens[index]?.getD (.eof, false)
    { kind, identifierLike }⟩

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.whereKeyword, true), (.whereKeyword, true), (.identifier, true),
     (.colon, false), (.identifier, true), (.comma, false), (.identifier, true),
     (.colon, false), (.identifier, true), (.openBrace, false)]) 0 true = ⟨2, 10⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.openParen, false), (.whereKeyword, true), (.identifier, true),
     (.colon, false), (.identifier, true), (.openBrace, false), (.closeBrace, false),
     (.closeParen, false), (.assign, false)]) 0 true = ⟨9, 9⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.whereKeyword, true), (.identifier, true), (.colon, false), (.semicolon, false),
     (.assign, false)]) 0 true = ⟨0, 3⟩ := by decide

example : scanLocalFunctionHeaderTail (localHeaderInput
    [(.colon, false), (.whereKeyword, true), (.identifier, true), (.colon, false),
     (.identifier, true), (.assign, false)]) 0 false = ⟨5, 5⟩ := by decide

end ParserProofs.Tests.LocalDeclarationTails

section

/- Original module: DeclarationModifierConflicts. -/

namespace ParserProofs.Tests.DeclarationModifierConflicts

open ParserProofs.DeclarationModifierConflicts

example :
    emissions .member
      (fun modifier => [.abstract, .final, .openModifier, .privateModifier].contains modifier)
      (fun modifier => modifier != .privateModifier) =
        [(.abstract, .final), (.final, .abstract), (.openModifier, .final),
          (.privateModifier, .openModifier)] := by decide

example :
    emissions .member (fun modifier => [.abstract, .final, .openModifier].contains modifier)
      (fun _ => true) = [(.final, .abstract), (.openModifier, .final)] := by decide

end ParserProofs.Tests.DeclarationModifierConflicts

end

section

/-! ## StatementKind -/

namespace ParserProofs

-- explicit control kinds preserved regardless of children
#guard decide (skEncode (skClassify 1 []) = 1)
#guard decide (skEncode (skClassify 2 [1, 2]) = 2)
#guard decide (skEncode (skClassify 3 [0]) = 3)

-- call candidate with paren child → callExpr
#guard decide (skEncode (skClassify 4 [0, 2]) = 4)

-- call candidate with block child → callExpr
#guard decide (skEncode (skClassify 4 [1]) = 4)

-- call candidate with neither → statement
#guard decide (skEncode (skClassify 4 [0, 0]) = 0)
#guard decide (skEncode (skClassify 4 []) = 0)

-- other leading kinds → statement
#guard decide (skEncode (skClassify 0 [1, 2]) = 0)
#guard decide (skEncode (skClassify 5 [1]) = 0)

-- both bits set still callExpr
#guard decide (skEncode (skClassify 4 [3]) = 4)

end ParserProofs

end

section

/-! ## StatementRanges -/

namespace ParserProofs.Tests

open ParserProofs

def other : Nat := 0
def semi : Nat := 1
def nl : Nat := 256
def cont : Nat := 512

-- Single group, no splits.
example : srScan [other, other] = [(0, 2)] := by decide

-- Semicolon split; semicolons are excluded from ranges.
example : srScan [other, semi, other] = [(0, 1), (2, 3)] := by decide

-- Consecutive semicolons produce no empty ranges.
example : srScan [other, semi, semi, other] = [(0, 1), (3, 4)] := by decide

-- Leading semicolons are skipped.
example : srScan [semi, semi, other] = [(2, 3)] := by decide

-- Newline split without continuation.
example : srScan [other, other + nl, other] = [(0, 1), (1, 3)] := by decide

-- Newline with continuation: no split.
example : srScan [other, other + nl + cont, other] = [(0, 3)] := by decide

-- Leading newline token: no empty first range.
example : srScan [other + nl, other] = [(0, 2)] := by decide

-- Nested parens suppress semicolons and newlines.
example : srScan [other, 4, other, semi, other + nl, 5] = [(0, 6)] := by decide

-- Braces suppress splits.
example : srScan [other, 8, other, semi, 9] = [(0, 5)] := by decide

-- Templates suppress splits.
example : srScan [other, 10, other, semi, 11] = [(0, 5)] := by decide

-- Depth closes: after the paren closes, splits resume.
example : srScan [4, semi, 5, other, semi, other] = [(0, 4), (5, 6)] := by decide

-- Order preservation across several splits.
example : srScan [other, semi, other, other + nl, other] = [(0, 1), (2, 3), (3, 5)] := by decide

end ParserProofs.Tests

end

section
namespace ParserProofs.Tests.DeclarationIdentifierSpans

#guard ParserProofs.DeclarationIdentifiers.scan "".toUTF8 == #[]
#guard ParserProofs.DeclarationIdentifiers.scan "tail".toUTF8 == #[(0, 4)]
#guard ParserProofs.DeclarationIdentifiers.scan "alpha_2 Beta9".toUTF8 == #[(0, 7), (8, 13)]
#guard ParserProofs.DeclarationIdentifiers.scan "42abc".toUTF8 == #[(2, 5)]
#guard ParserProofs.DeclarationIdentifiers.scan "a.b".toUTF8 == #[(0, 1), (2, 3)]
#guard ParserProofs.DeclarationIdentifiers.scan "`two words` x".toUTF8 == #[(1, 10), (12, 13)]
#guard ParserProofs.DeclarationIdentifiers.scan "`x`y".toUTF8 == #[(1, 2), (3, 4)]
#guard ParserProofs.DeclarationIdentifiers.scan "é_9 名".toUTF8 == #[(0, 4), (5, 8)]
#guard ParserProofs.DeclarationIdentifiers.scan "`` `bad\nnext".toUTF8 == #[(1, 1), (4, 7), (8, 12)]
#guard ParserProofs.DeclarationIdentifiers.scanInput 4 (fun i =>
  if i == 1 then 0x2E else 0xFF) == #[(0, 1), (2, 4)]

end ParserProofs.Tests.DeclarationIdentifierSpans
end
