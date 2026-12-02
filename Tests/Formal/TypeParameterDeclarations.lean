import Lean
import ParserProofs.Runtime.TypeParameterScans

set_option warningAsError true

namespace TypeArguments.TypeParameterOracle

open TypeArguments.FFI

private structure SpelledToken where
  source : String
  kind : Kind
  typeLikeName : Bool := false

private def token (source : String) (kind : Kind) (typeLikeName : Bool := false) : SpelledToken :=
  ⟨source, kind, typeLikeName⟩

private def alphabet : List SpelledToken :=
  [token " <" .openAngle, token " >" .closeAngle, token " T" .other true,
   token " ," .comma, token " :" .colon]

private def allOfLength : Nat → List (List SpelledToken)
  | 0 => [[]]
  | n + 1 => alphabet.flatMap fun item => (allOfLength n).map (item :: ·)

private def additionalCases : List (List SpelledToken) :=
  [ [token " out" .varianceOut, token " T" .other true]
  , [token " in" .varianceIn, token " T" .other true]
  , [token " reified" .reifiedKeyword, token " T" .other true]
  , [token " out" .varianceOut, token " reified" .reifiedKeyword, token " T" .other true]
  , [token "@" .at, token "A" .other true, token " @" .at, token " ," .comma,
      token " T" .other true]
  , [token " T" .other true, token " :" .colon, token " Map" .other true, token " <" .openAngle,
      token " K" .other true, token " ," .comma, token " V" .other true, token " >" .closeAngle,
      token " ," .comma, token " U" .other true]
  , [token " T" .other true, token " :" .colon, token " (" .openParen, token " A" .other true,
      token " ," .comma, token " B" .other true, token " )" .closeParen, token " -> " .other,
      token " C" .other true, token " ," .comma, token " U" .other true]
  , [token " T" .other true, token " :" .colon, token " [" .openBracket, token " A" .other true,
      token " ," .comma, token " B" .other true, token " ]" .closeBracket, token " ," .comma,
      token " U" .other true]
  , [token " T" .other true, token " :" .colon, token " {" .openBrace, token " A" .other true,
      token " ," .comma, token " B" .other true, token " }" .closeBrace, token " ," .comma,
      token " U" .other true]
  , [token " T" .other true, token " :" .colon, token " ," .comma, token " U" .other true]
  ]

private def toInput (tokens : List SpelledToken) : Input :=
  { count := tokens.length
    read := fun index =>
      match tokens[index]? with
      | some item =>
          { kind := item.kind, identifierLike := item.typeLikeName, typeLikeName := item.typeLikeName }
      | none => { kind := .eof } }

private def varianceName : TypeParameterVariance → String
  | .invariant => "invariant"
  | .contravariant => "in"
  | .out => "out"

private def boundJson : Option (Nat × Nat) → Lean.Json
  | none => Lean.Json.null
  | some (start, endIndex) => Lean.Json.mkObj
      [("start", Lean.toJson start), ("end", Lean.toJson endIndex)]

private def parameterJson : TypeParameterEvent → Option Lean.Json
  | .annotation _ _ => none
  | .parameter nameIndex bound variance isReified =>
      some <| Lean.Json.mkObj
        [("nameIndex", Lean.toJson nameIndex),
         ("bound", boundJson bound),
         ("variance", Lean.toJson (varianceName variance)),
         ("isReified", Lean.toJson isReified)]

private def annotationJson : TypeParameterEvent → Option Lean.Json
  | .annotation start endIndex =>
      some <| Lean.Json.mkObj [("start", Lean.toJson start), ("end", Lean.toJson endIndex)]
  | .parameter _ _ _ _ => none

private def oracleCase (body : List SpelledToken) : Lean.Json :=
  let tokens := token "<" .openAngle :: body
  let input := toInput tokens
  let (finalState, events) := scanTypeParameterEvents input { index := 0 } (input.count + 1)
  let source := String.join (tokens.map (·.source))
  Lean.Json.mkObj
    [("source", Lean.toJson source),
     ("tokenCount", Lean.toJson input.count),
     ("finalIndex", Lean.toJson finalState.index),
     ("parameters", Lean.Json.arr ((events.filterMap parameterJson).toArray)),
     ("annotations", Lean.Json.arr ((events.filterMap annotationJson).toArray))]

def oracle : List Lean.Json :=
  let generated := (List.range 5).flatMap allOfLength
  (generated ++ additionalCases).map oracleCase

end TypeArguments.TypeParameterOracle

def main : IO Unit :=
  IO.println (Lean.Json.arr TypeArguments.TypeParameterOracle.oracle.toArray).compress
