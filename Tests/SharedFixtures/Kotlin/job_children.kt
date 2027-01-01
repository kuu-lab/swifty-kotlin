import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking

class Custom(private val owner: Job) : Job by Job() {
    override val children: Sequence<Job> get() = owner.children
}

fun read(job: Job): Sequence<Job> = job.children
fun safe(job: Job?): Sequence<Job>? = job?.children

fun main() {
    val getter: (Job) -> Sequence<Job> = Job::children
    val root = Job()
    val first = Job(root)
    val second = Job(root)
    val cursor = read(root).iterator()
    println(cursor.next() === first)
    println(cursor.next() === second)
    println(!cursor.hasNext())
    println(safe(null) == null)
    println(safe(root)?.iterator()?.next() === first)
    println(getter(root).iterator().next() === first)
    println(read(Custom(root)).iterator().next() === first)
    first.cancel()
    println(read(root).iterator().next() === second)
    second.cancel()
    println(!read(root).iterator().hasNext())

    val detached = Job(NonCancellable)
    println(!read(NonCancellable).iterator().hasNext())
    println(!NonCancellable.children.iterator().hasNext())
    detached.cancel()

    runBlocking {
        val task = launch(start = CoroutineStart.LAZY) {}
        val child = Job(task)
        println(read(task).iterator().next() === child)
        println(getter(task).iterator().next() === child)
        child.cancel()
        println(!read(task).iterator().hasNext())
        task.cancel()
    }
}
