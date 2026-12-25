import ParserProofs.LSPProtocolPlans

namespace ParserProofs.Runtime.DiagnosticJSONQuote

structure Input where
  bytes : ByteArray

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

-- @describe word ParserProofs.Runtime.DiagnosticJSONQuote.run
def run (input : Input) : Result := Id.run do
  let some text := String.fromUTF8? input.bytes
    | return ⟨false, 0, #[]⟩
  let bytes := (ParserProofs.DiagnosticJSON.quote text).toUTF8
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then
    words := words.push word
  return ⟨true, bytes.size.toUInt64, words⟩

end ParserProofs.Runtime.DiagnosticJSONQuote

namespace ParserProofs.Runtime.DiagnosticOverflow

inductive Action where
  | create
  | discard
  | promote
  deriving DecidableEq

def decideAction (hasNotice noticeIsError droppedIsError : Bool) : Action :=
  match hasNotice, noticeIsError, droppedIsError with
  | false, _, _ => .create
  | true, false, true => .promote
  | _, _, _ => .discard

theorem create_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .create ↔ hasNotice = false := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

theorem discard_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .discard ↔
      hasNotice = true ∧ (noticeIsError = true ∨ droppedIsError = false) := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

theorem promote_iff (hasNotice noticeIsError droppedIsError : Bool) :
    decideAction hasNotice noticeIsError droppedIsError = .promote ↔
      hasNotice = true ∧ noticeIsError = false ∧ droppedIsError = true := by
  cases hasNotice <;> cases noticeIsError <;> cases droppedIsError <;> decide

structure Input where
  hasNotice : Bool
  noticeIsError : Bool
  droppedIsError : Bool

structure Result where
  action : Action

-- @describe scalar ParserProofs.Runtime.DiagnosticOverflow.run
def run (input : Input) : Result :=
  ⟨decideAction input.hasNotice input.noticeIsError input.droppedIsError⟩

end ParserProofs.Runtime.DiagnosticOverflow

/-
Record-shaped JSON-RPC frame plan for the generated scan binding.
Action codes: 0 needMoreHeader, 1 terminate, 2 dropHeader, 3 discardFrame,
4 needBody, 5 consumeFrame.
-/

namespace ParserProofs.Runtime.JSONRPCFrame

open ParserProofs.JSONRPCFrame

structure Input where
  bytes : ByteArray
  maxBody : UInt64
  maxHeader : UInt64

structure Result where
  action : UInt64
  first : UInt64
  second : UInt64
  third : UInt64

private def actionCode : FrameAction → Nat
  | .needMoreHeader => 0
  | .terminate => 1
  | .dropHeader => 2
  | .discardFrame => 3
  | .needBody => 4
  | .consumeFrame => 5

/-- Interpret the UInt64 bits as a two's-complement signed value so negative
Swift-side sentinel limits round-trip through the generated word ABI. -/
private def signedOfBits (u : UInt64) : Int :=
  let n := u.toNat
  if n ≥ 9223372036854775808 then Int.ofNat (n - 9223372036854775808) - 9223372036854775808
  else Int.ofNat n

-- @describe word ParserProofs.Runtime.JSONRPCFrame.run
def run (input : Input) : Result :=
  let plan := framePlan (ByteInput.ofArray input.bytes) (signedOfBits input.maxBody) (signedOfBits input.maxHeader)
  ⟨UInt64.ofNat (actionCode plan.action), UInt64.ofNat plan.first, UInt64.ofNat plan.second, UInt64.ofNat plan.third⟩

end ParserProofs.Runtime.JSONRPCFrame

/-
Record-shaped LSP const-removal edit range for the generated scan binding.
-/

namespace ParserProofs.Runtime.LSPEditRangeConst

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  first : UInt64
  second : UInt64

private def decodeTokens (words : Array UInt64) : List LSPEditToken :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := 4 * i
    let cls := words[base]!.toNat
    let flags := words[base + 1]!.toNat
    ⟨cls, flags % 2, (flags / 2) % 2, (flags / 4) % 2, words[base + 2]!.toNat, words[base + 3]!.toNat⟩

-- @describe word ParserProofs.Runtime.LSPEditRangeConst.run
def run (input : Input) : Result :=
  match constRemoval (decodeTokens input.words) with
  | none => ⟨0, 0, 0⟩
  | some (a, b) => ⟨1, UInt64.ofNat a, UInt64.ofNat b⟩

end ParserProofs.Runtime.LSPEditRangeConst

/-
Record-shaped LSP override-insertion edit range for the generated scan binding.
Tokens arrive as flat 4-words-per-token words (cls, packed flags, startPos, endPos);
flags bit 0 = fileMatch, bit 1 = inRange, bit 2 = gapWS.
-/

namespace ParserProofs.Runtime.LSPEditRangeOverride

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  pos : UInt64

private def decodeTokens (words : Array UInt64) : List LSPEditToken :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := 4 * i
    let cls := words[base]!.toNat
    let flags := words[base + 1]!.toNat
    ⟨cls, flags % 2, (flags / 2) % 2, (flags / 4) % 2, words[base + 2]!.toNat, words[base + 3]!.toNat⟩

-- @describe word ParserProofs.Runtime.LSPEditRangeOverride.run
def run (input : Input) : Result :=
  match overrideInsertion (decodeTokens input.words) with
  | none => ⟨0, 0⟩
  | some pos => ⟨1, UInt64.ofNat pos⟩

end ParserProofs.Runtime.LSPEditRangeOverride

namespace ParserProofs.Runtime.LSPReferenceSymbol

inductive BindingSource where
  | none
  | identifier
  | call
  | callableTarget
  | callableValue
  deriving DecidableEq

def select (identifier call callableTarget callableValue : Bool) : BindingSource :=
  if identifier then .identifier
  else if call then .call
  else if callableTarget then .callableTarget
  else if callableValue then .callableValue
  else .none

theorem identifierWins (call callableTarget callableValue : Bool) :
    select true call callableTarget callableValue = .identifier := rfl

theorem callWins (callableTarget callableValue : Bool) :
    select false true callableTarget callableValue = .call := rfl

theorem callableTargetWins (callableValue : Bool) :
    select false false true callableValue = .callableTarget := rfl

theorem callableValueWins :
    select false false false true = .callableValue := rfl

theorem unresolved :
    select false false false false = .none := rfl

@[export kswiftk_lean_lsp_reference_symbol_compute]
def compute (identifier call callableTarget callableValue : UInt8) : UInt8 :=
  match select (identifier != 0) (call != 0) (callableTarget != 0) (callableValue != 0) with
  | .none => 0
  | .identifier => 1
  | .call => 2
  | .callableTarget => 3
  | .callableValue => 4

structure Input where
  identifier : UInt8
  call : UInt8
  callableTarget : UInt8
  callableValue : UInt8

structure Result where
  source : UInt8

-- @describe scalar ParserProofs.Runtime.LSPReferenceSymbol.run
def run (input : Input) : Result :=
  ⟨compute input.identifier input.call input.callableTarget input.callableValue⟩

end ParserProofs.Runtime.LSPReferenceSymbol

namespace ParserProofs.Runtime.LSPServerDispatch

inductive Action where
  | ignore
  | initialize
  | shutdown (reply : Bool)
  | exit (code : UInt8)
  | didOpen
  | didChange
  | didSave
  | didClose
  | hover
  | definition
  | documentSymbol
  | codeAction
  | methodNotFound

def dispatch (method : Option String) (hasID shuttingDown : Bool) : Action :=
  match method with
  | none => .ignore
  | some "initialize" => .initialize
  | some "initialized" => .ignore
  | some "shutdown" => .shutdown hasID
  | some "exit" => .exit (if shuttingDown then 0 else 1)
  | some "textDocument/didOpen" => .didOpen
  | some "textDocument/didChange" => .didChange
  | some "textDocument/didSave" => .didSave
  | some "textDocument/didClose" => .didClose
  | some "textDocument/hover" => .hover
  | some "textDocument/definition" => .definition
  | some "textDocument/documentSymbol" => .documentSymbol
  | some "textDocument/codeAction" => .codeAction
  | some _ => if hasID then .methodNotFound else .ignore

theorem exit_code (hasID shuttingDown : Bool) :
    dispatch (some "exit") hasID shuttingDown = .exit (if shuttingDown then 0 else 1) := rfl

theorem shutdown_reply (hasID shuttingDown : Bool) :
    dispatch (some "shutdown") hasID shuttingDown = .shutdown hasID := rfl

structure DispatchInput where
  methodBytes : ByteArray
  hasMethod : Bool
  hasID : Bool
  shuttingDown : Bool

structure DispatchResult where
  action : UInt8
  shutdownReply : Bool := false
  exitCode : UInt8 := 0
  errorCodeBits : UInt32 := 0

-- @describe word ParserProofs.Runtime.LSPServerDispatch.run
def run (input : DispatchInput) : DispatchResult :=
  let method := if input.hasMethod then String.fromUTF8? input.methodBytes else none
  match dispatch method input.hasID input.shuttingDown with
  | .ignore => { action := 0 }
  | .initialize => { action := 1 }
  | .shutdown reply => { action := 2, shutdownReply := reply }
  | .exit code => { action := 3, exitCode := code }
  | .didOpen => { action := 4 }
  | .didChange => { action := 5 }
  | .didSave => { action := 6 }
  | .didClose => { action := 7 }
  | .hover => { action := 8 }
  | .definition => { action := 9 }
  | .documentSymbol => { action := 10 }
  | .codeAction => { action := 11 }
  | .methodNotFound => { action := 12, errorCodeBits := (Int32.ofInt (-32601)).toUInt32 }

end ParserProofs.Runtime.LSPServerDispatch
