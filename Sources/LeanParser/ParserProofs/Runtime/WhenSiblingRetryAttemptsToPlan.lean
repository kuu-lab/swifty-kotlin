import ParserProofs.WhenSiblingRetry

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryAttempts

structure Input where
  wasError : UInt8
  conforms : UInt8
  hasErrors : UInt8

structure Result where
  candidates : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryAttempts.run
def run (input : Input) : Result :=
  ⟨attempts (input.wasError != 0) (input.conforms != 0) (input.hasErrors != 0)⟩

end ParserProofs.Runtime.WhenSiblingRetryAttempts
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryExpectation

structure Input where
  siblingCount : UInt64
  includesCurrent : UInt8

structure Result where
  source : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryExpectation.run
def run (input : Input) : Result :=
  ⟨expectation input.siblingCount.toNat (input.includesCurrent != 0)⟩

end ParserProofs.Runtime.WhenSiblingRetryExpectation
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryFinish

structure Input where
  adopted : UInt8
  hasErrors : UInt8
  isNothing : UInt8

structure Result where
  restoreErrors : UInt8
  addSibling : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryFinish.run
def run (input : Input) : Result :=
  let adopted := input.adopted != 0
  ⟨if restore adopted (input.hasErrors != 0) then 1 else 0,
   if isSibling (!adopted) (input.isNothing != 0) then 1 else 0⟩

end ParserProofs.Runtime.WhenSiblingRetryFinish
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryGate

structure Input where
  hasExpectedType : UInt8

structure Result where
  willPlan : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryGate.run
def run (input : Input) : Result :=
  ⟨if enabled (input.hasExpectedType != 0) then 1 else 0⟩

end ParserProofs.Runtime.WhenSiblingRetryGate
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryPlan

structure Input where
  branches : Array UInt64
  errorType : UInt64
  nothingType : UInt64

structure Result where
  siblingCount : UInt64
  positions : Array UInt64

-- @describe word ParserProofs.Runtime.WhenSiblingRetryPlan.run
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
end
