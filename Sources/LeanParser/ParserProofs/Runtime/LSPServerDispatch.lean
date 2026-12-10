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

-- @describe word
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
