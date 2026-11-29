package kr.icare.icare_home;

import org.junit.Test;
import java.nio.file.Files;
import java.nio.file.Path;
import static org.junit.Assert.*;

public class ActivityQueueTest {
    @Test public void policyApplicationCannotStartAfterWithdrawal() throws Exception {
        ActivityQueue first = new ActivityQueue(Files.createTempDirectory("policy-epoch"));
        String epoch = first.enable();
        assertEquals("applied", first.withActiveEpoch(epoch, () -> "applied"));
        first.requestWithdrawal();
        assertNull(first.withActiveEpoch(epoch, () -> { throw new AssertionError("stale apply"); }));
    }
    @Test public void withdrawalWaitsForInFlightPolicyApplication() throws Exception {
        Path dir = Files.createTempDirectory("policy-race");
        ActivityQueue first = new ActivityQueue(dir);
        ActivityQueue second = new ActivityQueue(dir);
        String epoch = first.enable();
        var entered = new java.util.concurrent.CountDownLatch(1);
        var release = new java.util.concurrent.CountDownLatch(1);
        var pool = java.util.concurrent.Executors.newFixedThreadPool(2);
        try {
            var apply = pool.submit(() -> first.withActiveEpoch(epoch, () -> {
                entered.countDown();
                try { if (!release.await(5, java.util.concurrent.TimeUnit.SECONDS)) throw new AssertionError("timeout"); }
                catch (InterruptedException error) { throw new RuntimeException(error); }
                return true;
            }));
            assertTrue(entered.await(5, java.util.concurrent.TimeUnit.SECONDS));
            var withdraw = pool.submit(second::requestWithdrawal);
            assertThrows(java.util.concurrent.TimeoutException.class,
                () -> withdraw.get(100, java.util.concurrent.TimeUnit.MILLISECONDS));
            release.countDown();
            assertTrue(apply.get(5, java.util.concurrent.TimeUnit.SECONDS));
            withdraw.get(5, java.util.concurrent.TimeUnit.SECONDS);
            assertNull(first.withActiveEpoch(epoch, () -> true));
        } finally { release.countDown(); pool.shutdownNow(); }
    }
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
    @Test public void enqueueReportsDuplicateSeparatelyFromRevokedEpoch() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("activity-queue"));
        String epoch = queue.enable();
        assertEquals(ActivityQueue.EnqueueResult.QUEUED, queue.enqueueResult(epoch, "batch", "payload"));
        assertEquals(ActivityQueue.EnqueueResult.DUPLICATE, queue.enqueueResult(epoch, "batch", "payload"));
        queue.disable();
        assertEquals(ActivityQueue.EnqueueResult.DISABLED, queue.enqueueResult(epoch, "batch", "payload"));
    }
}
