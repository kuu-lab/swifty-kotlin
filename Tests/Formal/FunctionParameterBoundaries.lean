import Lean
import ParserProofs.FunctionParameterBoundaries

set_option warningAsError true

namespace FunctionParameterBoundaries

open TypeArguments.FFI

private structure SpelledToken where
  source : String
  token : LexToken

private def named (source : String) : SpelledToken :=
  ⟨" " ++ source, { kind := .identifier, identifierLike := true }⟩

private def name : SpelledToken := named "T"
private def comma : SpelledToken := ⟨" ,", { kind := .comma }⟩
private def colon : SpelledToken := ⟨" :", { kind := .colon }⟩
private def openAngle : SpelledToken := ⟨" <", { kind := .openAngle }⟩
private def closeAngle : SpelledToken := ⟨" >", { kind := .closeAngle }⟩
private def openParen : SpelledToken := ⟨" (", { kind := .openParen }⟩
private def closeParen : SpelledToken := ⟨" )", { kind := .closeParen }⟩
private def openBracket : SpelledToken := ⟨" [", { kind := .openBracket }⟩
private def closeBracket : SpelledToken := ⟨" ]", { kind := .closeBracket }⟩
private def openBrace : SpelledToken := ⟨" {", { kind := .openBrace }⟩
private def closeBrace : SpelledToken := ⟨" }", { kind := .closeBrace }⟩
private def arrow : SpelledToken := ⟨" ->", { kind := .arrow }⟩

private def alphabet : List SpelledToken := [name, comma, colon, openAngle, closeAngle]

private def allOfLength : Nat → List (List SpelledToken)
  | 0 => [[]]
  | length + 1 => alphabet.flatMap fun token => (allOfLength length).map (token :: ·)

private def additionalCases : List (List SpelledToken) :=
  [[openParen, named "Int", comma, named "String", closeParen],
   [named "Map", openAngle, named "Int", comma, named "String", closeAngle, comma, named "Result"],
   [named "Array", openAngle, openParen, named "Int", comma, named "String", closeParen,
    closeAngle, comma, named "Result"],
   [name, colon, named "Pair", openAngle, named "A", comma, named "B", closeAngle, comma, named "U"],
   [name, colon, openParen, named "A", comma, named "B", closeParen, arrow, named "C", comma, named "U"],
   [name, colon, named "A", openBracket, named "B", comma, named "C", closeBracket, comma, named "U"],
   [name, colon, named "A", openBrace, named "B", comma, named "C", closeBrace, comma, named "U"],
   [name, colon, named "String", comma],
   [comma, name],
   [named "Outer", openAngle, named "Inner", openAngle, named "A", comma, named "B", closeAngle,
    comma, named "C", closeAngle, comma, named "Result"]]

private def tokensFor (tokens : List SpelledToken) : List LexToken :=
  tokens.map (·.token) ++ [{ kind := .eof }]

private def sourceFor (tokens : List SpelledToken) : String :=
  String.join (tokens.map (·.source))

private def oracleCase (tokens : List SpelledToken) : Lean.Json :=
  let runtimeTokens := tokensFor tokens
  let input : Input := ⟨runtimeTokens.length, fun index => runtimeTokens[index]?.getD {}⟩
  let result := FunctionParameterBoundaries.nextBoundary input 0 tokens.length
  let boundary := result.getD ⟨0, 0, false⟩
  Lean.Json.mkObj
    [("source", Lean.toJson (sourceFor tokens)),
     ("tokenCount", Lean.toJson runtimeTokens.length),
     ("separator", Lean.toJson boundary.separator),
     ("typeStart", Lean.toJson boundary.typeStart),
     ("hasComma", Lean.toJson boundary.hasComma)]

def oracle : List Lean.Json :=
  ((List.range 5).flatMap allOfLength ++ additionalCases).map oracleCase

end FunctionParameterBoundaries

def main : IO Unit :=
  IO.println (Lean.Json.arr FunctionParameterBoundaries.oracle.toArray).compress
