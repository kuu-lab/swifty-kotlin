import ParserProofs.LongBranchLiteralCandidates
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.LongBranchLiteralCandidatesFFI

open ParserProofs.LongBranchLiteralCandidates

private def decodeKind : UInt64 → IO BranchKind
  | 0 => pure .long
  | 1 => pure .nothing
  | 2 => pure .int
  | 3 => pure .other
  | _ => throw (IO.userError "Invalid Long branch kind")

@[export kswiftk_lean_long_branch_literal_candidates_compute]
def compute (context wordCount : USize) : IO Unit := do
  let pairedCount ← LeanBatch.read context 0
  if pairedCount.toNat > wordCount.toNat - 1 then
    throw (IO.userError "Paired Long branch count exceeds the type count")
  let mut kinds : Array BranchKind := #[]
  for offset in [1:wordCount.toNat] do
    kinds := kinds.push (← decodeKind (← LeanBatch.read context (USize.ofNat offset)))
  for index in candidates kinds.toList pairedCount.toNat do
    LeanBatch.append context (UInt64.ofNat index)

end ParserProofs.Runtime.LongBranchLiteralCandidatesFFI
