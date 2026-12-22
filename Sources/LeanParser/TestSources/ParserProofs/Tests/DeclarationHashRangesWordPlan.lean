import ParserProofs.Runtime.IncrementalCacheRuntime

set_option warningAsError true

namespace ParserProofs.Tests.DeclarationHashRangesWordPlan

open ParserProofs.Runtime.DeclarationHashRangesFFI

#guard (run ⟨#[32]⟩).valid && (run ⟨#[32]⟩).ranges.isEmpty
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[32, 0, 16]⟩).valid
#guard (run ⟨#[32, 18446744073709551615, 20, 5, 10, 1, 1, 0, 0, 0]⟩).ranges ==
  #[0, 20, 5, 10, 0, 5, 10, 20, 1]
#guard (run ⟨#[8, 9223372036854775808, 9223372036854775807, 3, 11, 7, 0, 0, 2, 1]⟩).ranges ==
  #[0, 8, 3, 8, 0, 3, 8, 8, 1]
#guard (run ⟨#[20, 0, 10, 3, 8, 1, 1, 1, 1, 0]⟩).ranges ==
  #[0, 10, 0, 10, 0, 10, 10, 10, 0]
#guard (run ⟨#[20, 2, 10, 0, 0, 0, 0, 0, 0, 0, 13, 18, 14, 17, 1, 0, 0, 0, 1]⟩).ranges ==
  #[0, 10, 0, 10, 0, 10, 10, 10, 0, 10, 18, 14, 17, 10, 14, 17, 18, 0]

end ParserProofs.Tests.DeclarationHashRangesWordPlan
