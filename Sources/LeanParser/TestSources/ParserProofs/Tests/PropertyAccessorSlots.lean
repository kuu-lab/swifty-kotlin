import ParserProofs.PropertyAccessorToStub

set_option warningAsError true

namespace ParserProofs.Tests.PropertyAccessorSlots

open ParserProofs.PropertyAccessorSlots

#eval plan [
  { inheritedGetterSlot := some 0, inheritedSetterSlot := some 1, mutable := true },
  { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true },
  { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := false }
] 2

#eval freshCount { inheritedGetterSlot := none, inheritedSetterSlot := none, mutable := true }

end ParserProofs.Tests.PropertyAccessorSlots
