set_option warningAsError true

namespace ParserProofs.ZipCompressionPlan

inductive Action where
  | stored
  | deflate
  | unsupported
  deriving DecidableEq

def action (method : Nat) : Action :=
  if method == 0 then .stored else if method == 8 then .deflate else .unsupported

def storedPayloadValid (compressedSize uncompressedSize : Nat) : Bool :=
  compressedSize == uncompressedSize

theorem stored_method_selects_stored_payload :
    action 0 = .stored := rfl

theorem deflate_method_selects_inflate_payload :
    action 8 = .deflate := rfl

theorem other_methods_are_unsupported :
    action 1 = .unsupported ∧ action 99 = .unsupported ∧ action 65535 = .unsupported := by native_decide

theorem stored_size_requires_exact_compressed_size :
    storedPayloadValid 3 3 = true ∧ storedPayloadValid 2 3 = false ∧ storedPayloadValid 4 3 = false := by native_decide

end ParserProofs.ZipCompressionPlan
