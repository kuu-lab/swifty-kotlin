import ParserProofs.Runtime.TypeArgumentsFFI

set_option warningAsError true

namespace ParserProofs.Tests.MultiDollarScan

open ParserProofs.Runtime.MultiDollarScan

example : (run ⟨3, 2, 0⟩).kind = .literal := by decide
example : (run ⟨2, 2, 0⟩).kind = .expression := by decide
example : (run ⟨2, 5, 1⟩).kind = .simpleName := by decide
example : (run ⟨2, 5, 2⟩).kind = .simpleName := by decide
example : (run ⟨2, 5, 255⟩).kind = .literal := by decide
example : (run ⟨0, 5, 0⟩).kind = .literal := by decide

end ParserProofs.Tests.MultiDollarScan
