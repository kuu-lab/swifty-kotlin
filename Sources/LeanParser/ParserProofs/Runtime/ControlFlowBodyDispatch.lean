import ParserProofs.Runtime.TypeArgumentScans

namespace TypeArguments.FFI

inductive ControlFlowBodyDispatch where
  | inlineBody | block | ifStatement | whenStatement | tryStatement | loop
  deriving DecidableEq

def dispatchControlFlowBody : Kind → ControlFlowBodyDispatch
  | .openBrace => .block
  | .ifKeyword => .ifStatement
  | .whenKeyword => .whenStatement
  | .tryKeyword => .tryStatement
  | .forKeyword | .whileKeyword | .doKeyword => .loop
  | _ => .inlineBody

theorem dispatchControlFlowBodyIff (kind : Kind) (dispatch : ControlFlowBodyDispatch) :
    dispatchControlFlowBody kind = dispatch ↔
      match dispatch with
      | .block => kind = .openBrace
      | .ifStatement => kind = .ifKeyword
      | .whenStatement => kind = .whenKeyword
      | .tryStatement => kind = .tryKeyword
      | .loop => kind ∈ [.forKeyword, .whileKeyword, .doKeyword]
      | .inlineBody =>
        kind ∉ [.openBrace, .ifKeyword, .whenKeyword, .tryKeyword,
          .forKeyword, .whileKeyword, .doKeyword] := by
  cases kind <;> cases dispatch <;> simp [dispatchControlFlowBody]

@[export kswiftk_lean_dispatch_control_flow_body]
def dispatchControlFlowBodyFrom (kind : UInt8) : UInt8 :=
  match dispatchControlFlowBody (decodeKind kind) with
  | .inlineBody => 0
  | .block => 1
  | .ifStatement => 2
  | .whenStatement => 3
  | .tryStatement => 4
  | .loop => 5

end TypeArguments.FFI
