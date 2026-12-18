import ParserProofs.Runtime.FrontendControlFlowRuntime
import ParserProofs.LambdaParameters

set_option warningAsError true

namespace ParserProofs.Runtime.EnumEntryFallback

open TypeArguments.FFI

structure ScanInput where
  tokens : ByteArray

structure ScanResult where
  ranges : Array UInt64

def excludesEntry : Kind → Bool
  | .propertyKeyword | .funKeyword | .classKeyword | .objectKeyword | .interfaceKeyword
  | .typeAliasKeyword | .constructorKeyword => true
  | _ => false

def entryBoundary (depth : LambdaParameterDepth) (kind : Kind) : Option EnumBodyBoundary :=
  if depth.isTopLevel then enumBodyBoundary kind else none

theorem nestedTokensDoNotSplit (depth : LambdaParameterDepth) (kind : Kind)
    (nested : depth.isTopLevel = false) : entryBoundary depth kind = none := by
  simp [entryBoundary, nested]

theorem topLevelDelimiters :
    entryBoundary {} .comma = some .comma ∧
    entryBoundary {} .semicolon = some .semicolon ∧
    entryBoundary {} .closeBrace = some .closeBrace := by
  decide

private def findOpeningBrace (read : Nat → Kind) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if read index == .openBrace then some index else findOpeningBrace read (index + 1) fuel

private def appendRange (ranges : Array (Nat × Nat)) (start finish : Nat)
    (excluded : Bool) : Array (Nat × Nat) :=
  if start < finish && !excluded then ranges.push (start, finish) else ranges

private def collectRanges (read : Nat → Kind) (start index : Nat) (depth : LambdaParameterDepth)
    (excluded : Bool) (ranges : Array (Nat × Nat)) : Nat → Array (Nat × Nat)
  | 0 => appendRange ranges start index excluded
  | fuel + 1 =>
    let kind := read index
    match entryBoundary depth kind with
    | some .comma =>
      collectRanges read (index + 1) (index + 1) {} false (appendRange ranges start index excluded) fuel
    | some .semicolon | some .closeBrace => appendRange ranges start index excluded
    | none =>
      collectRanges read start (index + 1) (depth.step kind) (excluded || excludesEntry kind) ranges fuel

def segmentRanges (read : Nat → Kind) (size : Nat) : Array (Nat × Nat) :=
  match findOpeningBrace read 0 size with
  | none => #[]
  | some opening =>
    let start := opening + 1
    collectRanges read start start {} false #[] (size - start)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let ranges := segmentRanges (fun index => decodeKind (input.tokens[index]?.getD 0)) input.tokens.size
  ⟨ranges.foldl (fun output (start, finish) => (output.push start.toUInt64).push finish.toUInt64)
    (Array.emptyWithCapacity (ranges.size * 2))⟩

private def rangesFromKinds (tokens : Array Kind) : List (Nat × Nat) :=
  (segmentRanges (fun index => tokens[index]?.getD .other) tokens.size).toList

example : rangesFromKinds #[.identifier, .openBrace, .comma, .enumKeyword, .comma, .comma,
    .companionKeyword, .semicolon, .identifier, .closeBrace] = [(3, 4), (6, 7)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openParen, .identifier, .comma, .identifier,
    .closeParen, .comma, .companionKeyword, .closeBrace, .identifier] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .identifier, .semicolon, .identifier,
    .closeBrace, .comma, .companionKeyword, .closeBrace] = [(1, 7), (8, 9)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBracket, .identifier, .comma, .identifier,
    .closeBracket, .openAngle, .identifier, .comma, .identifier, .closeAngle, .comma,
    .companionKeyword] = [(1, 12), (13, 14)] := by
  decide

example : rangesFromKinds #[.openBrace, .enumKeyword, .openBrace, .funKeyword, .identifier,
    .closeBrace, .comma, .constructorKeyword, .comma, .companionKeyword, .semicolon] =
    [(9, 10)] := by
  decide

example : rangesFromKinds #[.identifier, .comma, .identifier, .semicolon, .closeBrace] = [] := by
  decide

end ParserProofs.Runtime.EnumEntryFallback
