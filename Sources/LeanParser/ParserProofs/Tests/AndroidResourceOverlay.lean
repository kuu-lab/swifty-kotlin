import ParserProofs.AndroidResourceOverlay

namespace ParserProofs.Tests.AndroidResourceOverlay

open ParserProofs.AndroidResourceOverlay

private def bytes (text : String) : AOBytes :=
  (text.toUTF8.toList).map UInt8.toNat

private def zpkg : AOBytes := bytes "z.lib"
private def apkg : AOBytes := bytes "a.lib"
private def appkg : AOBytes := bytes "app"

-- Dependency resources reverse the resolver's dependents-first order.
example : (aoPlan [some zpkg, none, some apkg] appkg false).resourceInputOrder = [2, 1, 0] := by
  native_decide

-- The app marker is after every library overlay and selects `-R` mode.
example :
    (aoPlan [some zpkg, none, some apkg] appkg true).resourceInputOrder = [2, 1, 0, 3] ∧
    (aoPlan [some zpkg, none, some apkg] appkg true).appResourceInput = .overlay := by
  native_decide

-- Without library overlays the app archive is the single positional base input.
example :
    (aoPlan [] appkg true).resourceInputOrder = [0] ∧
    (aoPlan [] appkg true).appResourceInput = .base ∧
    (aoPlan [] appkg true).generatesR = true := by
  native_decide

-- No resources means no input and no `--java` output directory.
example :
    (aoPlan [] appkg false).resourceInputOrder = [] ∧
    (aoPlan [] appkg false).appResourceInput = .none ∧
    (aoPlan [] appkg false).generatesR = false := by
  native_decide

-- Extra packages are deduplicated, the app package is removed, and the
-- remaining package keys are emitted in lexicographic order.
example :
    (aoPlan [some zpkg, none, some apkg, some zpkg, some appkg] appkg true).extraPackageIndices = [2, 0] := by
  native_decide

-- Byte ordering is prefix-aware, matching package-name ordering.
example :
    aoByteLE (bytes "lib") (bytes "lib.feature") = true ∧
    aoByteLE (bytes "lib.feature") (bytes "lib") = false ∧
    aoByteLE (bytes "lib.b") (bytes "lib2") = true := by
  native_decide

end ParserProofs.Tests.AndroidResourceOverlay
