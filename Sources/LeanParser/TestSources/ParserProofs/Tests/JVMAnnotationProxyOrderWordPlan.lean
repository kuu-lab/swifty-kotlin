import ParserProofs.Runtime.JVMAnnotationsReifiedRuntime

set_option warningAsError true

namespace ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan

open ParserProofs.Runtime.JVMAnnotationProxyOrder

#guard (run ⟨#[0]⟩).valid && (run ⟨#[0]⟩).order.isEmpty
-- Required members follow defaults in declaration order. "Aa" and "BB" hash to the same bucket.
#guard (run ⟨#[5, 0, 3, 65, 97, 0, 3, 66, 66, 1]⟩).order == #[1, 3, 4, 0, 2]
#guard (run ⟨#[1, 2, 65535]⟩).valid
#guard (run ⟨#[1, 3, 55357, 56960]⟩).order == #[0]
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[2, 0]⟩).valid
#guard !(run ⟨#[1, 3, 65]⟩).valid
#guard !(run ⟨#[1, 2, 65536]⟩).valid
#guard !(run ⟨#[1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 0, 0]⟩).valid

end ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan
