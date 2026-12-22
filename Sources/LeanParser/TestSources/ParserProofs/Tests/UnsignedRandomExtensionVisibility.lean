import ParserProofs.Runtime.UnsignedRandomExtensionVisibility

set_option warningAsError true

namespace ParserProofs.Tests.UnsignedRandomExtensionVisibility

open ParserProofs.Runtime.UnsignedRandomExtensionVisibility

private def withImports (imports : Array UInt64) (calleeName : UInt64 := 3) : ScanInput :=
  ⟨imports, 0, 0, 1, 2, 3, 3, calleeName⟩

example : (run (withImports #[])).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0] 4)).visible = true := by decide
example : (run (withImports #[1, 2, 3, 4, 0])).visible = false := by decide
example : (run (withImports #[1, 2, 0, 0, 1])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 0, 0])).visible = true := by decide
example : (run (withImports #[1, 2, 0, 4, 1] 4)).visible = false := by decide
example : (run (withImports #[1, 2, 3, 0, 1])).visible = false := by decide
example : (run (withImports #[1, 4, 3, 0, 0, 1, 2, 3, 0, 0])).visible = true := by decide

end ParserProofs.Tests.UnsignedRandomExtensionVisibility
