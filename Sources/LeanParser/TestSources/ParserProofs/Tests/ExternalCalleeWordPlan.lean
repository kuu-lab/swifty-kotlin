import ParserProofs.Runtime.ReflectionMetadataRuntime

set_option warningAsError true

namespace ParserProofs.Tests.ExternalCalleeWordPlan

open ParserProofs.Runtime.ExternalCalleeNamesFFI

#guard (run ⟨#[]⟩).valid && (run ⟨#[]⟩).pairs.isEmpty
#guard !(run ⟨#[7]⟩).valid
#guard !(run ⟨#[7, 0, 1, 8, 0]⟩).valid
#guard (run ⟨#[7, 0, 3, 7, 0, 2, 7, 0, 5]⟩).pairs == #[7, 5]
#guard (run ⟨#[7, 1, 1, 8, 1, 1]⟩).pairs == #[0, 1]
#guard (run ⟨#[7, 1, 2]⟩).pairs == #[7, 2]
#guard (run ⟨#[7, 18446744073709551615, 1]⟩).pairs == #[7, 1]
#guard (run ⟨#[18446744073709551615, 0, 18446744073709551615]⟩).pairs ==
  #[18446744073709551615, 18446744073709551615]

end ParserProofs.Tests.ExternalCalleeWordPlan
