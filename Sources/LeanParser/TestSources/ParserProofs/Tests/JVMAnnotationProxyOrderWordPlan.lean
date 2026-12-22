import ParserProofs.Runtime.JVMAnnotationsReifiedRuntime

set_option warningAsError true

namespace ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan

open ParserProofs.Runtime.JVMAnnotationProxyOrder

#guard (run ⟨#[0]⟩).valid && (run ⟨#[0]⟩).order.isEmpty
-- Required members follow defaults in declaration order. "Aa" and "BB" hash to the same bucket.
#guard (run ⟨#[5, 0, 3, 65, 97, 0, 3, 66, 66, 1]⟩).order == #[1, 3, 4, 0, 2]
#guard (run ⟨#[1, 2, 65535]⟩).valid
#guard (run ⟨#[1, 3, 55357, 56960]⟩).order == #[0]
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[2, 0]⟩).valid
#guard !(run ⟨#[1, 3, 65]⟩).valid
#guard !(run ⟨#[1, 2, 65536]⟩).valid
#guard !(run ⟨#[1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 0, 0]⟩).valid

end ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan

namespace ParserProofs.Tests.JVMAnnotationValue

open ParserProofs.JVMAnnotationValue

private def fixture (bytes : Array UInt8) : ByteInput :=
  ⟨bytes.size, fun index => bytes[index]!⟩

private def nest (header : Array UInt8) (depth : Nat) (leaf : Array UInt8) : Array UInt8 :=
  (List.replicate depth header).foldr (· ++ ·) leaf

example : (scan (fixture (nest #[91, 0, 1] 63 #[91, 0, 0])) false).isSome = true := by native_decide
example : scan (fixture (nest #[91, 0, 1] 64 #[91, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) true =
    some ⟨194, #[]⟩ := by native_decide
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0, 3]) false =
    some ⟨16, #[⟨.annotation, 1, 1, 0⟩, ⟨.array, 2, 0, 2⟩,
      ⟨.constant, 258, 0, 0⟩, ⟨.string, 3, 0, 0⟩]⟩ := by decide +kernel
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0]) true =
    none := by decide +kernel

end ParserProofs.Tests.JVMAnnotationValue
