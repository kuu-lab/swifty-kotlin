import ParserProofs.WhenExpressionPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryAttempts

structure Input where
  wasError : Bool
  conforms : Bool
  hasErrors : Bool

structure Result where
  candidates : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryAttempts.run
def run (input : Input) : Result :=
  ⟨attempts input.wasError input.conforms input.hasErrors⟩

end ParserProofs.Runtime.WhenSiblingRetryAttempts
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryExpectation

structure Input where
  siblingCount : UInt64
  includesCurrent : Bool

structure Result where
  source : UInt8

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryExpectation.run
def run (input : Input) : Result :=
  ⟨expectation input.siblingCount.toNat input.includesCurrent⟩

end ParserProofs.Runtime.WhenSiblingRetryExpectation
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryFinish

structure Input where
  adopted : Bool
  hasErrors : Bool
  isNothing : Bool

structure Result where
  restoreErrors : Bool
  addSibling : Bool

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryFinish.run
def run (input : Input) : Result :=
  ⟨restore input.adopted input.hasErrors,
   isSibling (!input.adopted) input.isNothing⟩

end ParserProofs.Runtime.WhenSiblingRetryFinish
end

section
open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryGate

structure Input where
  hasExpectedType : Bool

structure Result where
  willPlan : Bool

-- @describe scalar ParserProofs.Runtime.WhenSiblingRetryGate.run
def run (input : Input) : Result :=
  ⟨enabled input.hasExpectedType⟩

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
