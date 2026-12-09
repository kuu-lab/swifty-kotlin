import ParserProofs.ExpectActualMatching
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.ExpectActualMatchingFFI

open ParserProofs.ExpectActualMatching
open ParserProofs.Runtime.LeanBatch

@[export kswiftk_lean_expect_actual_order_compute]
def order (context count : USize) : IO Unit := do
  if count.toNat % 2 != 0 then
    throw (IO.userError "Invalid expect order input")
  let mut expects := #[]
  for index in [:count.toNat / 2] do
    let depth ← read context (USize.ofNat (2 * index))
    let id ← read context (USize.ofNat (2 * index + 1))
    expects := expects.push (⟨depth.toNat, id.toNat⟩, index)
  for (_, index) in orderExpects expects.toList do
    append context (UInt64.ofNat index)

private def flag (flags : UInt64) (index : Nat) : Bool :=
  (flags >>> UInt64.ofNat index) &&& 1 != 0

@[export kswiftk_lean_expect_actual_candidates_compute]
def candidates (context count : USize) : IO Unit := do
  if count.toNat < 2 || count.toNat % 2 != 0 then
    throw (IO.userError "Invalid actual candidate input")
  let flags ← read context 0
  let directCount := (← read context 1).toNat
  let candidateCount := (count.toNat - 2) / 2
  if directCount > candidateCount then
    throw (IO.userError "Too many direct actual candidates")
  let expect : ExpectKind := ⟨flag flags 0, flag flags 1, flag flags 2⟩
  let mut direct := #[]
  let mut aliases := #[]
  for index in [:candidateCount] do
    let id ← read context (USize.ofNat (2 + 2 * index))
    let flags ← read context (USize.ofNat (3 + 2 * index))
    let candidate : Candidate :=
      ⟨index, id.toNat, flag flags 0, flag flags 1, flag flags 2, flag flags 3⟩
    if index < directCount then
      direct := direct.push candidate
    else
      aliases := aliases.push candidate
  let result := plan expect direct.toList aliases.toList
  append context (if result.hasDirectActual then 1 else 0)
  for index in result.indices do
    append context (UInt64.ofNat index)

@[export kswiftk_lean_expect_actual_missing_compute]
def missing (commonModule hasDirectActual optionalExpectation : UInt8) : IO UInt64 :=
  pure (if shouldDiagnoseMissing (commonModule != 0) (hasDirectActual != 0)
    (optionalExpectation != 0) then 1 else 0)

end ParserProofs.Runtime.ExpectActualMatchingFFI
