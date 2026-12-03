import ParserProofs.JSONRPCFrame

set_option warningAsError true

namespace ParserProofs.Runtime.JSONRPCFrameFFI

open ParserProofs.JSONRPCFrame

@[extern "kswiftk_lean_jsonrpc_frame_byte_at"]
opaque byteAt (context index : USize) : UInt8

def makeInput (context count : USize) : ByteInput :=
  ⟨count.toNat, fun index => byteAt context index.toUSize⟩

def actionCode : FrameAction → Nat
  | .needMoreHeader => 0
  | .terminate => 1
  | .dropHeader => 2
  | .discardFrame => 3
  | .needBody => 4
  | .consumeFrame => 5

/-- Output words are `[action, first, second, third]` from `FramePlan`. -/
@[export kswiftk_lean_jsonrpc_frame_compute]
def compute (context count : USize) (maxBody maxHeader : Int) : Array Nat :=
  let plan := framePlan (makeInput context count) maxBody maxHeader
  #[actionCode plan.action, plan.first, plan.second, plan.third]

end ParserProofs.Runtime.JSONRPCFrameFFI
