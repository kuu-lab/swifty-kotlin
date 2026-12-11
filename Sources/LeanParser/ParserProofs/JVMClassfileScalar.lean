import Std.Tactic

namespace ParserProofs.JVMClassfileScalar

def u2 (value : Fin 65536) : Fin 256 × Fin 256 :=
  (⟨value.val / 256, by have := value.isLt; omega⟩,
   ⟨value.val % 256, by omega⟩)

def u4 (value : Fin 4294967296) : Fin 256 × Fin 256 × Fin 256 × Fin 256 :=
  (⟨value.val / 16777216, by have := value.isLt; omega⟩,
   ⟨value.val / 65536 % 256, by omega⟩,
   ⟨value.val / 256 % 256, by omega⟩,
   ⟨value.val % 256, by omega⟩)

theorem u2_bigEndian (value : Fin 65536) :
    (u2 value).1.val * 256 + (u2 value).2.val = value.val := by
  simp only [u2]
  omega

theorem u4_bigEndian (value : Fin 4294967296) :
    (u4 value).1.val * 16777216 + (u4 value).2.1.val * 65536 +
    (u4 value).2.2.1.val * 256 + (u4 value).2.2.2.val = value.val := by
  simp only [u4]
  omega

end ParserProofs.JVMClassfileScalar
