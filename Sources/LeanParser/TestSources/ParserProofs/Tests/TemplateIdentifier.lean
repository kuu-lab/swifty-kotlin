import ParserProofs.StringTemplateLexing

namespace TemplateIdentifier

theorem asciiRules (scalar : UInt32) (ascii : scalar < 0x80) (isStart : Bool) :
    accepts scalar isStart =
      ((0x41 ≤ scalar && scalar ≤ 0x5A) || (0x61 ≤ scalar && scalar ≤ 0x7A) ||
        scalar == 0x5F || (!isStart && 0x30 ≤ scalar && scalar ≤ 0x39)) := by
  have allAscii : ∀ (n : Fin 128) (s : Bool),
      accepts (UInt32.ofNat n.val) s =
        ((0x41 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x5A) ||
         (0x61 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x7A) ||
          UInt32.ofNat n.val == 0x5F ||
          (!s && 0x30 ≤ UInt32.ofNat n.val && UInt32.ofNat n.val ≤ 0x39)) := by
    decide
  have hlt : scalar.toNat < 128 := ascii
  have h := allAscii ⟨scalar.toNat, hlt⟩ isStart
  simpa [UInt32.ofNat_toNat] using h

end TemplateIdentifier
