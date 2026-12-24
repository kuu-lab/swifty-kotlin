import java.util.Arrays;
import java.util.Iterator;
import java.util.List;
import java.util.ArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import kotlin.sequences.Sequence;
import kotlin.sequences.SequencesKt;

public final class LegacySequenceFlatMapIndexedConsumer {
    public static void main(String[] args) {
        AtomicInteger calls = new AtomicInteger();
        Sequence<String> values = () -> Arrays.asList("a", "b").iterator();
        Sequence<String> legacy = SequencesKt.flatMapIndexed(values, (index, value) -> {
            calls.incrementAndGet();
            return () -> Arrays.asList(index + ":" + value, value).iterator();
        });
        if (calls.get() != 0) throw new AssertionError("legacy call is not lazy");
        List<String> result = new ArrayList<>();
        for (Iterator<String> it = legacy.iterator(); it.hasNext(); ) result.add(it.next());
        if (!result.equals(Arrays.asList("0:a", "a", "1:b", "b")) || calls.get() != 2) {
            throw new AssertionError(result);
        }
        System.out.println("legacy indexed Sequence ABI: OK");
    }
}
