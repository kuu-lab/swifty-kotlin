import ParserProofs.Runtime.GenuineDeclarations

set_option warningAsError true

namespace TypeArguments.FFI

inductive BlockDispatch where
  | eof | close | statement | constructor | declaration | recover
  deriving DecidableEq

structure BlockDispatchContext where
  isClassBody : Bool
  atBlockStart : Bool
  previous : Kind

def blockPriorityDispatch (input : Input) (index : Nat) (scope : BlockDispatchContext) :
    Option BlockDispatch :=
  let token := input.get index
  if token.kind = .eof then some .eof
  else if token.kind = .closeBrace then some .close
  else if labelStartsAt input index then some .statement
  else if scope.isClassBody && token.constructorKeyword then some .constructor
  else none

def blockNeedsPrefix (kind : Kind) (isClassBody : Bool) : Bool :=
  kind == .context || (!isClassBody && kind == .at)

def blockDeclarationBoundary (input : Input) (index : Nat) (scope : BlockDispatchContext) : Bool :=
  let token := input.get index
  token.newline || scope.atBlockStart || scope.previous == .semicolon || scope.previous == .closeBrace ||
    (scope.isClassBody && token.companionKeyword && (input.get (index + 1)).kind == .objectKeyword)

def blockDispatchAfterPrefix (input : Input) (index : Nat) (scope : BlockDispatchContext)
    (prefixVerdict : GenuineVerdict) : BlockDispatch :=
  let token := input.get index
  if isBareDeclarationStart token.kind && prefixVerdict == .declaration &&
      !objectExpressionAt input index && !anonymousFunctionAt input index &&
      blockDeclarationBoundary input index scope then .declaration
  else if shouldStopStatementBefore true token.newline token.kind then .recover
  else .statement

-- A missing result requests the existing declaration-prefix scan and its effects.
def blockDispatch (input : Input) (index : Nat) (scope : BlockDispatchContext)
    (prefixVerdict : Option GenuineVerdict) : Option BlockDispatch :=
  match blockPriorityDispatch input index scope with
  | some action => some action
  | none =>
    if blockNeedsPrefix (input.get index).kind scope.isClassBody then
      prefixVerdict.map (blockDispatchAfterPrefix input index scope)
    else some (blockDispatchAfterPrefix input index scope .declaration)

theorem blockDispatchAtEOF (terminal : (input.get index).kind = .eof) :
    blockDispatch input index scope prefixVerdict = some .eof := by
  simp [blockDispatch, blockPriorityDispatch, terminal]

theorem blockDispatchAtCloseBrace (terminal : (input.get index).kind = .closeBrace) :
    blockDispatch input index scope prefixVerdict = some .close := by
  simp [blockDispatch, blockPriorityDispatch, terminal]

theorem blockDispatchAfterRequestedProbe (requested : blockDispatch input index scope none = none) :
    blockDispatch input index scope (some verdict) =
      some (blockDispatchAfterPrefix input index scope verdict) := by
  cases priority : blockPriorityDispatch input index scope with
  | some action => simp [blockDispatch, priority] at requested
  | none =>
    by_cases needsPrefix : blockNeedsPrefix (input.get index).kind scope.isClassBody
    · simp [blockDispatch, priority, needsPrefix]
    · simp [blockDispatch, priority, needsPrefix] at requested

theorem blockDeclarationBoundaryIff :
    blockDeclarationBoundary input index scope = true ↔
      (input.get index).newline = true ∨ scope.atBlockStart = true ∨
      scope.previous = .semicolon ∨ scope.previous = .closeBrace ∨
      (scope.isClassBody = true ∧ (input.get index).companionKeyword = true ∧
        (input.get (index + 1)).kind = .objectKeyword) := by
  simp [blockDeclarationBoundary, Bool.or_assoc, Bool.and_assoc]

def encodeBlockDispatch : BlockDispatch → UInt64
  | .eof => 0
  | .close => 1
  | .statement => 2
  | .constructor => 3
  | .declaration => 4
  | .recover => 5

@[export kswiftk_lean_block_dispatch]
def blockDispatchFrom (context count start : USize) (flags : UInt8) (workLimit : UInt32) :
    IO UInt64 := do
  let input := callbackInput context count
  let index := start.toNat
  let scope : BlockDispatchContext :=
    ⟨flags &&& 1 != 0, flags &&& 2 != 0, decodeKind (flags >>> 2)⟩
  if let some action := blockDispatch input index scope none then
    return encodeBlockDispatch action
  let prefixVerdict ← runGenuineDeclarationAt context input index workLimit.toNat
  return encodeBlockDispatch (blockDispatchAfterPrefix input index scope prefixVerdict)

end TypeArguments.FFI
