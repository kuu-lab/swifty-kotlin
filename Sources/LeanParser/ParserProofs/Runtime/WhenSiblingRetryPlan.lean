import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryPlan

structure Input where
  branches : Array UInt64
  errorType : UInt64
  nothingType : UInt64

structure Result where
  siblingCount : UInt64
  positions : Array UInt64

-- @describe word
def run (input : Input) : Result := Id.run do
  let mut siblings := #[]
  let mut retries := #[]
  for index in [:input.branches.size] do
    let branch := input.branches[index]!
    let type := branch >>> 1
    if isSibling (type == input.errorType) (type == input.nothingType) then
      siblings := siblings.push index.toUInt64
    if branch &&& 1 == 1 then
      retries := retries.push index.toUInt64
  return ⟨siblings.size.toUInt64, siblings ++ retries⟩

end ParserProofs.Runtime.WhenSiblingRetryPlan
