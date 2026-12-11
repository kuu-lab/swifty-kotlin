import ParserProofs.ProtoVarint

namespace ParserProofs.Tests.KlibUVarint

private def decode (bytes : List Nat) : ProtoVarint.Result :=
  ProtoVarint.decodeUInt32 ⟨bytes.length, fun index => bytes[index]?.getD 0⟩

example : decode [] = .truncated 0 := by decide
example : decode [150, 1, 255] = .success 150 2 := by decide
example : decode [128, 128, 128, 128] = .truncated 4 := by decide
example : decode [128, 128, 128, 128, 0] = .success 0 5 := by decide
example : decode [255, 255, 255, 255, 15] = .success (2^32 - 1) 5 := by decide
example : decode [128, 128, 128, 128, 16] = .overflow 5 := by decide
example : decode [128, 128, 128, 128, 128, 0] = .overflow 5 := by decide

end ParserProofs.Tests.KlibUVarint
