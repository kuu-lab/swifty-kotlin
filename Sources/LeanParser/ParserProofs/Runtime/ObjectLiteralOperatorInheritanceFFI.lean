import ParserProofs.ObjectLiteralOperatorInheritance

set_option warningAsError true

namespace ParserProofs.Runtime.ObjectLiteralOperatorInheritanceFFI

open ParserProofs.ObjectLiteralOperatorInheritance

@[extern "kswiftk_lean_object_literal_operator_parent"]
opaque readParent (context : USize) (owner : UInt32) (index : UInt64) : IO UInt64

@[extern "kswiftk_lean_object_literal_operator_candidate"]
opaque readCandidate (context : USize) (owner name : UInt32) (index : UInt64) (field : UInt8) :
    IO UInt64

private partial def appendParents (context : USize) (stack : Array UInt32) (owner : UInt32)
    (index : UInt64) : IO (Array UInt32) := do
  let parent ← readParent context owner index
  if parent > 0xffffffff then return stack
  appendParents context (stack.push parent.toUInt32) owner (index + 1)

private def headerAt (context : USize) (owner name : UInt32) (index : UInt64) :
    IO (Option CandidateHeader) := do
  let header ← readCandidate context owner name index 0
  if header == 0xffffffffffffffff then return none
  return some {
    name := (header >>> 2).toUInt32
    isFunction := header &&& 1 == 1
    isOperator := header &&& 2 == 2
  }

@[export kswiftk_lean_object_literal_inherits_operator]
def compute (context : USize) (owner name : UInt32) (arity : UInt64) : IO UInt64 := do
  return if ← inheritsOperator
    (fun stack owner => appendParents context stack owner 0)
    (headerAt context)
    (fun owner name index => readCandidate context owner name index 1)
    (fun owner name index => readCandidate context owner name index 2)
    owner name arity
  then 1 else 0

end ParserProofs.Runtime.ObjectLiteralOperatorInheritanceFFI
