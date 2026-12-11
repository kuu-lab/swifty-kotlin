import ParserProofs.TemplateIdentifier
import Std.Tactic.BVDecide

namespace TemplateIdentifier

theorem asciiRules (scalar : UInt32) (ascii : scalar < 0x80) (isStart : Bool) :
    accepts scalar isStart =
      ((0x41 ≤ scalar && scalar ≤ 0x5A) || (0x61 ≤ scalar && scalar ≤ 0x7A) ||
        scalar == 0x5F || (!isStart && 0x30 ≤ scalar && scalar ≤ 0x39)) := by
  simp only [accepts, ite_eq_left ascii]
  bv_decide

end TemplateIdentifier
