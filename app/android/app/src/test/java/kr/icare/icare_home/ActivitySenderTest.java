package kr.icare.icare_home;

import org.junit.Test;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayDeque;
import static org.junit.Assert.*;

public class ActivitySenderTest {
    private static final String ME = "{\"id\":\"child\",\"role\":\"child\",\"family\":{\"id\":\"family\"},\"scopes\":[\"usage\"]}";
    private static ActivityQueue queue() throws Exception {
        ActivityQueue queue = new ActivityQueue(Files.createTempDirectory("activity-send"));
        String epoch = queue.enable();
        queue.enqueue(epoch, "batch", "{\"batchId\":\"batch\"}");
        return queue;
    }
    @Test public void sendsExactPayloadAndRemovesOnlyConfirmedBatch() throws Exception {
        ActivityQueue queue = queue();
        Factory factory = new Factory(new Connection(200, ME), new Connection(200, "{\"accepted\":true,\"batchId\":\"batch\"}"));
        assertEquals(ActivitySender.Result.SENT, new ActivitySender(queue, factory).send("https://example.com", "token", "child", false));
        assertTrue(queue.entries().isEmpty());
        assertEquals("POST", factory.used[1].getRequestMethod());
        assertEquals("Bearer token", factory.used[1].getRequestProperty("Authorization"));
        assertEquals("{\"batchId\":\"batch\"}", factory.used[1].sent.toString("UTF-8"));
    }
    @Test public void wrongAccountOrMissingConsentNeverSendsBatch() throws Exception {
        ActivityQueue queue = queue();
        Factory wrong = new Factory(new Connection(200, ME.replace("child\",\"role", "other\",\"role")));
        assertEquals(ActivitySender.Result.WRONG_ACCOUNT, new ActivitySender(queue, wrong).send("https://example.com", "token", "child", false));
        Factory revoked = new Factory(new Connection(200, ME.replace("[\"usage\"]", "[]")));
        assertEquals(ActivitySender.Result.CONSENT_REQUIRED, new ActivitySender(queue, revoked).send("https://example.com", "token", "child", false));
        assertEquals(1, wrong.count);
        assertEquals(1, revoked.count);
        assertEquals(1, queue.entries().size());
    }
    @Test public void transientErrorsAndUnconfirmedReceiptsKeepPayload() throws Exception {
        ActivityQueue queue = queue();
        Factory unavailable = new Factory(new Connection(503, ""));
        assertEquals(ActivitySender.Result.RETRY, new ActivitySender(queue, unavailable).send("https://example.com", "token", "child", false));
        Factory mismatch = new Factory(new Connection(200, ME), new Connection(200, "{\"accepted\":true,\"batchId\":\"different\"}"));
        assertEquals(ActivitySender.Result.RETRY, new ActivitySender(queue, mismatch).send("https://example.com", "token", "child", false));
        assertEquals(1, queue.entries().size());
    }
    @Test public void rejectsUnsafeOriginBeforeSendingCredentials() throws Exception {
        ActivityQueue queue = queue();
        Factory factory = new Factory();
        assertEquals(ActivitySender.Result.REJECTED, new ActivitySender(queue, factory).send("http://example.com", "token", "child", false));
        assertEquals(ActivitySender.Result.REJECTED, new ActivitySender(queue, factory).send("https://user:pass@example.com", "token", "child", false));
        assertEquals(0, factory.count);
    }
    @Test public void rejectedBatchDoesNotBlockLaterBatches() throws Exception {
        ActivityQueue queue = queue();
        queue.enqueue(queue.epoch(), "later", "{\"batchId\":\"later\"}");
        Factory factory = new Factory(new Connection(200, ME), new Connection(422, ""),
            new Connection(200, ME), new Connection(200, "{\"accepted\":true,\"batchId\":\"later\"}"));
        assertEquals(ActivitySender.Result.REJECTED, new ActivitySender(queue, factory).send("https://example.com", "token", "child", false));
        assertEquals(1, queue.entries().size());
        assertEquals("batch", queue.entries().get(0).batchId);
    }
    @Test public void withdrawalInterruptsAnInFlightUpload() throws Exception {
        ActivityQueue queue = queue();
        var started = new java.util.concurrent.CountDownLatch(1);
        var stopped = new java.util.concurrent.CountDownLatch(1);
        Connection upload = new Connection(200, "") {
            @Override public int getResponseCode() throws IOException {
                started.countDown();
                try { stopped.await(5, java.util.concurrent.TimeUnit.SECONDS); }
                catch (InterruptedException error) { Thread.currentThread().interrupt(); }
                throw new IOException("cancelled");
            }
            @Override public void disconnect() { stopped.countDown(); }
        };
        Factory factory = new Factory(new Connection(200, ME), upload);
        var executor = java.util.concurrent.Executors.newSingleThreadExecutor();
        try {
            var send = executor.submit(() -> new ActivitySender(queue, factory).send("https://example.com", "token", "child", false));
            assertTrue(started.await(5, java.util.concurrent.TimeUnit.SECONDS));
            new ActivityUpload(queue).withdraw();
            assertEquals(ActivitySender.Result.REVOKED, send.get(5, java.util.concurrent.TimeUnit.SECONDS));
            assertTrue(queue.entries().isEmpty());
            assertTrue(queue.withdrawalPending());
        } finally { stopped.countDown(); executor.shutdownNow(); }
    }
    static final class Factory implements ActivitySender.Connections {
        final ArrayDeque<Connection> pending = new ArrayDeque<>();
        final Connection[] used = new Connection[10]; int count;
        Factory(Connection... items) { for (Connection item : items) pending.add(item); }
        public HttpURLConnection open(URL url) { Connection c = pending.remove(); used[count++] = c; return c; }
    }
    static class Connection extends HttpURLConnection {
        final int status; final String body; final ByteArrayOutputStream sent = new ByteArrayOutputStream();
        Connection(int status, String body) throws MalformedURLException { super(new URL("https://example.com")); this.status=status; this.body=body; }
        public void connect() {}
        public void disconnect() {}
        public boolean usingProxy() { return false; }
        public int getResponseCode() throws IOException { return status; }
        public InputStream getInputStream() { return new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8)); }
        public OutputStream getOutputStream() { return sent; }
    }
}
