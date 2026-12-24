import ParserProofs.ListViewModificationChecks

namespace ParserProofs.Runtime.ListViewMemberCheck

structure Input where
  bytes : ByteArray
  ownerByteCount : UInt64

structure Result where
  valid : Bool
  needsCheck : Bool

-- @describe word ParserProofs.Runtime.ListViewMemberCheck.run
def run (input : Input) : Result := Id.run do
  let split := input.ownerByteCount.toNat
  if split > input.bytes.size then
    return ⟨false, false⟩
  let some owner := String.fromUTF8? (input.bytes.extract 0 split)
    | return ⟨false, false⟩
  let some member := String.fromUTF8? (input.bytes.extract split input.bytes.size)
    | return ⟨false, false⟩
  return ⟨true, ParserProofs.ListViewCheckTargets.memberNeedsCheck owner member⟩

end ParserProofs.Runtime.ListViewMemberCheck

namespace ParserProofs.Runtime.ListViewABINameCheck

structure Input where
  bytes : ByteArray
  isBridge : Bool

structure Result where
  valid : Bool
  needsCheck : Bool

-- @describe word ParserProofs.Runtime.ListViewABINameCheck.run
def run (input : Input) : Result := Id.run do
  let some name := String.fromUTF8? input.bytes
    | return ⟨false, false⟩
  return ⟨true, if input.isBridge then
    ParserProofs.ListViewCheckTargets.bridgeChecksItself name
  else ParserProofs.ListViewCheckTargets.argumentNeedsCheck name⟩

end ParserProofs.Runtime.ListViewABINameCheck
