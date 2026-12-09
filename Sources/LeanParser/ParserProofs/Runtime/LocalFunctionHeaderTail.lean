import ParserProofs.Runtime.WhereClauseScans

set_option warningAsError true

namespace TypeArguments.FFI

private def startsLocalFunctionWhereClause (input : Input) (index : Nat) : Bool :=
  index + 2 < input.count && (input.get index).kind == .whereKeyword &&
    (input.get (index + 1)).identifierLike && (input.get (index + 2)).kind == .colon

private def isLocalFunctionBodyStart (kind : Kind) : Bool :=
  kind == .assign || kind == .openBrace

private def scanLocalFunctionBoundary (input : Input) (stop : Nat → Kind → Bool)
    (index : Nat) (depth : WhereClauseDepth) : Nat → Nat
  | 0 => index
  | work + 1 =>
    if index < input.count then
      let kind := (input.get index).kind
      if depth.isAtTopLevel && stop index kind then index
      else scanLocalFunctionBoundary input stop (index + 1) (depth.track kind) work
    else index

structure LocalFunctionHeaderTail where
  returnTypeEnd : Nat
  bodyStart : Nat
  deriving DecidableEq

def scanLocalFunctionHeaderTail (input : Input) (start : Nat) (allowsWhereClause : Bool) :
    LocalFunctionHeaderTail :=
  let returnTypeEnd :=
    if start < input.count && (input.get start).kind == .colon then
      scanLocalFunctionBoundary input
        (fun index kind => isLocalFunctionBodyStart kind ||
          (allowsWhereClause && kind == .whereKeyword && startsLocalFunctionWhereClause input index))
        (start + 1) {} (input.count - (start + 1))
    else start
  let bodyStart :=
    if allowsWhereClause && startsLocalFunctionWhereClause input returnTypeEnd then
      scanLocalFunctionBoundary input
        (fun _ kind => isLocalFunctionBodyStart kind || kind == .semicolon)
        (returnTypeEnd + 1) {} (input.count - (returnTypeEnd + 1))
    else returnTypeEnd
  ⟨returnTypeEnd, bodyStart⟩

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

@[extern "kswiftk_lean_write_local_function_return_type_end"]
opaque writeLocalFunctionReturnTypeEnd (context endIndex : USize) : IO Unit

@[export kswiftk_lean_local_function_header_tail]
def localFunctionHeaderTailFrom (context count start : USize) (allowsWhereClause : UInt8) : IO UInt64 := do
  let tail := scanLocalFunctionHeaderTail (callbackInput context count) start.toNat (allowsWhereClause != 0)
  writeLocalFunctionReturnTypeEnd context tail.returnTypeEnd.toUSize
  return tail.bodyStart.toUInt64

end TypeArguments.FFI
