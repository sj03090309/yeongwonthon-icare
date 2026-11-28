package kr.icare.icare_home;

import org.junit.Test;
import java.nio.file.Files;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import static org.junit.Assert.*;

public class ActivityUploadTest {
    @Test public void successRemovesOnlyAcceptedBatchAndFailureKeepsExactPayload() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("upload"));
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "{exact payload}");
        ActivityUpload uploader = new ActivityUpload(queue);
        ActivityQueue.Entry entry = queue.entries().get(0);
        assertEquals(ActivityUpload.Result.RETRY, uploader.send(entry, new Call(false)));
        assertEquals("{exact payload}", queue.entries().get(0).payload);
        assertEquals(ActivityUpload.Result.ACCEPTED, uploader.send(entry, new Call(true)));
        assertTrue(queue.entries().isEmpty());
    }

    @Test public void forgedPayloadCannotBeSentUsingExistingReceipt() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("upload"));
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "original");
        ActivityQueue.Entry entry = queue.entries().get(0);
        ActivityQueue.Entry forged = new ActivityQueue.Entry(entry.batchId, "different", entry.receipt);
        Call call = new Call(true);
        assertEquals(ActivityUpload.Result.REVOKED, new ActivityUpload(queue).send(forged, call));
        assertFalse(call.started);
        assertEquals("original", queue.entries().get(0).payload);
    }
    @Test public void withdrawalCancelsInFlightAndRejectsLateSuccessAfterReconsent() throws Exception {
        var path = Files.createTempDirectory("upload");
        ActivityQueue queue = new ActivityQueue(path);
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "old");
        ActivityQueue.Entry old = queue.entries().get(0);
        ActivityUpload worker = new ActivityUpload(queue);
        ActivityUpload ui = new ActivityUpload(new ActivityQueue(path));
        BlockingCall call = new BlockingCall();
        var executor = Executors.newSingleThreadExecutor();
        try {
            var result = executor.submit(() -> worker.send(old, call));
            assertTrue(call.started.await(5, TimeUnit.SECONDS));
            ui.disable();
            assertTrue(call.cancelled.await(5, TimeUnit.SECONDS));
            String newEpoch = ui.enable();
            queue.enqueue(newEpoch, "one", "new");
            call.finish.countDown();
            assertEquals(ActivityUpload.Result.REVOKED, result.get(5, TimeUnit.SECONDS));
            assertEquals("new", queue.entries().get(0).payload);
        } finally { call.finish.countDown(); executor.shutdownNow(); }
    }

    @Test public void withdrawalCancelsUploadAndPersistsServerRequest() throws Exception {
        var dir = Files.createTempDirectory("upload");
        ActivityQueue queue = new ActivityQueue(dir);
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "payload");
        ActivityUpload upload = new ActivityUpload(queue);
        BlockingCall call = new BlockingCall();
        var executor = Executors.newSingleThreadExecutor();
        try {
            var result = executor.submit(() -> upload.send(queue.entries().get(0), call));
            assertTrue(call.started.await(5, TimeUnit.SECONDS));
            String request = upload.withdraw();
            assertTrue(call.cancelled.await(5, TimeUnit.SECONDS));
            assertEquals(request, new ActivityQueue(dir).withdrawalId());
            assertThrows(IllegalStateException.class, upload::enable);
            call.finish.countDown();
            assertEquals(ActivityUpload.Result.REVOKED, result.get(5, TimeUnit.SECONDS));
        } finally { call.finish.countDown(); executor.shutdownNow(); }
    }
    @Test public void staleAndConcurrentUploadAreNotSent() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("upload"));
        String epoch = queue.enable();
        queue.enqueue(epoch, "one", "payload");
        ActivityQueue.Entry entry = queue.entries().get(0);
        ActivityUpload uploader = new ActivityUpload(queue);
        BlockingCall call = new BlockingCall();
        var executor = Executors.newSingleThreadExecutor();
        try {
            var result = executor.submit(() -> uploader.send(entry, call));
            assertTrue(call.started.await(5, TimeUnit.SECONDS));
            Call other = new Call(true);
            assertEquals(ActivityUpload.Result.BUSY, uploader.send(entry, other));
            assertFalse(other.started);
            call.finish.countDown();
            assertEquals(ActivityUpload.Result.ACCEPTED, result.get(5, TimeUnit.SECONDS));
            assertEquals(ActivityUpload.Result.REVOKED, uploader.send(entry, other));
            assertFalse(other.started);
        } finally { call.finish.countDown(); executor.shutdownNow(); }
    }

    static final class Call implements ActivityUpload.Call {
        final boolean accepted;
        boolean started;
        Call(boolean accepted) { this.accepted = accepted; }
        public boolean execute(String payload) { started = true; return accepted; }
        public void cancel() {}
    }
    static final class BlockingCall implements ActivityUpload.Call {
        final CountDownLatch started = new CountDownLatch(1), cancelled = new CountDownLatch(1), finish = new CountDownLatch(1);
        public boolean execute(String payload) throws java.io.IOException {
            started.countDown();
            try { if (!finish.await(5, TimeUnit.SECONDS)) throw new java.io.IOException("timeout"); }
            catch (InterruptedException e) { Thread.currentThread().interrupt(); throw new java.io.IOException(e); }
            return true;
        }
        public void cancel() { cancelled.countDown(); }
    }
}
