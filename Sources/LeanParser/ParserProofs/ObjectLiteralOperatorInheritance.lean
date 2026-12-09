import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ObjectLiteralOperatorInheritance

structure CandidateHeader where
  name : UInt32
  isFunction : Bool
  isOperator : Bool

def CandidateHeader.matches (candidate : CandidateHeader) (name : UInt32) : Bool :=
  candidate.name == name && candidate.isFunction && candidate.isOperator

theorem matches_iff (candidate : CandidateHeader) (name : UInt32) :
    candidate.matches name = true ↔
      candidate.name = name ∧ candidate.isFunction = true ∧ candidate.isOperator = true := by
  simp [CandidateHeader.matches, and_assoc]

private partial def matchingMember
    (headerAt : UInt64 → IO (Option CandidateHeader))
    (arityAt ownerAt : UInt64 → IO UInt64)
    (owner name : UInt32) (arity index : UInt64) : IO Bool := do
  let some header ← headerAt index | return false
  if header.matches name then
    if (← arityAt index) == arity then
      if (← ownerAt index) == owner.toUInt64 then return true
  matchingMember headerAt arityAt ownerAt owner name arity (index + 1)

private partial def walk
    (parents : Array UInt32 → UInt32 → IO (Array UInt32))
    (memberHeader : UInt32 → UInt32 → UInt64 → IO (Option CandidateHeader))
    (memberArity memberOwner : UInt32 → UInt32 → UInt64 → IO UInt64)
    (name : UInt32) (arity : UInt64)
    (stack : Array UInt32) (visited : Std.HashSet UInt32) : IO Bool := do
  let some current := stack.back? | return false
  let rest := stack.pop
  if visited.contains current then
    return ← walk parents memberHeader memberArity memberOwner name arity rest visited
  if ← matchingMember
    (memberHeader current name) (memberArity current name) (memberOwner current name)
    current name arity 0
  then return true
  let pending ← parents rest current
  walk parents memberHeader memberArity memberOwner name arity pending (visited.insert current)

def inheritsOperator
    (parents : Array UInt32 → UInt32 → IO (Array UInt32))
    (memberHeader : UInt32 → UInt32 → UInt64 → IO (Option CandidateHeader))
    (memberArity memberOwner : UInt32 → UInt32 → UInt64 → IO UInt64)
    (owner name : UInt32) (arity : UInt64) : IO Bool := do
  let stack ← parents #[] owner
  walk parents memberHeader memberArity memberOwner name arity stack {}

end ParserProofs.ObjectLiteralOperatorInheritance
