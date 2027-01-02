/// Full JVM method identity within a caller-owned class scope.
/// The return descriptor participates; owner-qualified and parameter-only
/// keys have different semantics and remain separate.
package func jvmMemberKey(_ method: JVMForeignMethod) -> String {
    method.name + method.descriptor
}
