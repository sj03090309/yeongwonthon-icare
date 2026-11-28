package kr.icare.icare_home;

import org.junit.Test;
import java.io.DataOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import static org.junit.Assert.*;

public class ActivityQueueTest {
    @Test public void preservesExactPayloadAcrossRestartAndAcknowledgesOnlyMatchingEntry() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue first = new ActivityQueue(dir);
        String epoch = first.enable();
        String payload = "{\"batchId\":\"batch-1\",\"usage\":[{\"durationMs\":60}]}";
        assertTrue(first.enqueue(epoch, "batch-1", payload));
        assertFalse(first.enqueue(epoch, "batch-1", payload));
        ActivityQueue second = new ActivityQueue(dir);
        ActivityQueue.Entry entry = second.entries().get(0);
        assertEquals("batch-1", entry.batchId);
        assertEquals(payload, entry.payload);
        assertFalse(second.acknowledge("batch-1", "wrong"));
        assertTrue(second.acknowledge(entry.batchId, entry.receipt));
        assertTrue(new ActivityQueue(dir).entries().isEmpty());
    }

    @Test public void withdrawalClearsQueueAndFencesStaleOperationsEvenAfterReenabling() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue queue = new ActivityQueue(dir);
        String oldEpoch = queue.enable();
        assertTrue(queue.enqueue(oldEpoch, "same", "old"));
        ActivityQueue.Entry old = queue.entries().get(0);
        queue.disable();
        ActivityQueue restarted = new ActivityQueue(dir);
        assertFalse(restarted.enabled());
        assertTrue(restarted.entries().isEmpty());
        assertFalse(restarted.enqueue(oldEpoch, "other", "old"));
        String newEpoch = restarted.enable();
        assertNotEquals(oldEpoch, newEpoch);
        assertFalse(queue.enqueue(oldEpoch, "old", "old"));
        assertTrue(restarted.enqueue(newEpoch, "same", "new"));
        assertTrue(queue.entries(oldEpoch).isEmpty());
        assertEquals("new", queue.entries(newEpoch).get(0).payload);
        assertFalse(queue.acknowledge(old.batchId, old.receipt));
        assertEquals("new", queue.entries().get(0).payload);
    }

    @Test public void preservesLegacyQueuedPayloadWhenAddingDurableWithdrawal() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        try (DataOutputStream out = new DataOutputStream(Files.newOutputStream(dir.resolve("activity-queue")))) {
            out.writeBoolean(true);
            out.writeInt(5);
            out.writeBytes("epoch");
            out.writeInt(1);
            for (String value : new String[]{"id", "payload", "receipt"}) {
                out.writeInt(value.length());
                out.writeBytes(value);
            }
        }
        ActivityQueue queue = new ActivityQueue(dir);
        assertEquals("payload", queue.entries("epoch").get(0).payload);
        String withdrawal = queue.requestWithdrawal();
        assertEquals(withdrawal, new ActivityQueue(dir).withdrawalId());
        assertTrue(new ActivityQueue(dir).entries().isEmpty());
    }

    @Test public void disableRemovesInterruptedTemporaryWrites() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue queue = new ActivityQueue(dir);
        queue.enable();
        Path abandoned = dir.resolve(".activity-queue-dead.tmp");
        Files.write(abandoned, "private payload".getBytes(java.nio.charset.StandardCharsets.UTF_8));
        queue.disable();
        assertFalse(Files.exists(abandoned));
        assertFalse(new ActivityQueue(dir).enabled());
    }

    @Test public void separateInstancesSerializeConcurrentRegistrations() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue first = new ActivityQueue(dir);
        ActivityQueue second = new ActivityQueue(dir);
        String epoch = first.enable();
        var pool = java.util.concurrent.Executors.newFixedThreadPool(4);
        try {
            var tasks = new java.util.ArrayList<java.util.concurrent.Future<?>>();
            for (int i = 0; i < 40; i++) {
                final int id = i;
                tasks.add(pool.submit(() -> {
                    try { (id % 2 == 0 ? first : second).enqueue(epoch, "id-" + id, "payload-" + id); }
                    catch (java.io.IOException e) { throw new RuntimeException(e); }
                }));
            }
            for (var task : tasks) task.get();
        } finally { pool.shutdownNow(); }
        assertEquals(40, new ActivityQueue(dir).entries().size());
    }
    @Test public void failedWriteDoesNotReplaceCommittedQueue() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue queue = new ActivityQueue(dir);
        String epoch = queue.enable();
        queue.enqueue(epoch, "valid", "payload");
        String tooLarge = "x".repeat(2 * 1024 * 1024 + 1);
        assertThrows(java.io.IOException.class, () -> queue.enqueue(epoch, "large", tooLarge));
        ActivityQueue restarted = new ActivityQueue(dir);
        assertEquals(1, restarted.entries().size());
        assertEquals("valid", restarted.entries().get(0).batchId);
    }
    @Test public void offlineWithdrawalStaysPendingAndBlocksReenableAcrossRestart() throws Exception {
        Path dir = Files.createTempDirectory("activity-queue");
        ActivityQueue queue = new ActivityQueue(dir);
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "payload");
        String withdrawal = queue.requestWithdrawal();
        ActivityQueue restarted = new ActivityQueue(dir);
        assertFalse(restarted.enabled());
        assertTrue(restarted.withdrawalPending());
        assertTrue(restarted.entries().isEmpty());
        assertThrows(IllegalStateException.class, restarted::enable);
        assertFalse(restarted.acknowledgeWithdrawal("stale"));
        assertTrue(restarted.acknowledgeWithdrawal(withdrawal));
        ActivityQueue after = new ActivityQueue(dir);
        assertFalse(after.withdrawalPending());
        assertNotEquals(epoch, after.enable());
    }
    @Test public void sameBatchIdWithDifferentPayloadIsRejected() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("activity-queue"));
        String epoch = queue.enable();
        queue.enqueue(epoch, "batch", "first");
        assertThrows(IllegalArgumentException.class, () -> queue.enqueue(epoch, "batch", "different"));
        assertEquals("first", queue.entries().get(0).payload);
    }
}
