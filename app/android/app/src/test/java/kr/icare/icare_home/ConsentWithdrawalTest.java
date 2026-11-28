package kr.icare.icare_home;

import org.junit.Test;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import static org.junit.Assert.*;

public class ConsentWithdrawalTest {
    @Test public void verifiesChildBeforeRevokingAndAcknowledgesOnlyEmptyScopes() throws Exception {
        ActivityQueue queue = new ActivityQueue(java.nio.file.Files.createTempDirectory("consent"));
        String id = queue.requestWithdrawal();
        var factory = new Factory(new Connection(200, "{\"id\":\"child\",\"role\":\"child\"}"), new Connection(200, "{\"activeScopes\":[]}"));
        ConsentWithdrawal service = new ConsentWithdrawal(queue, factory);
        assertEquals(ConsentWithdrawal.Result.ACKNOWLEDGED, service.send("https://example.com", "token", "child", false));
        assertFalse(queue.withdrawalPending());
        assertFalse(queue.acknowledgeWithdrawal(id));
        assertEquals("PUT", factory.used[1].getRequestMethod());
        assertEquals(id, factory.used[1].getRequestProperty("Idempotency-Key"));
        assertEquals("Bearer token", factory.used[1].getRequestProperty("Authorization"));
    }
    @Test public void wrongAccountAndExpiredSessionKeepRequestPending() throws Exception {
        ActivityQueue queue = new ActivityQueue(java.nio.file.Files.createTempDirectory("consent"));
        queue.requestWithdrawal();
        var wrong = new Factory(new Connection(200, "{\"id\":\"other\",\"role\":\"child\"}"));
        assertEquals(ConsentWithdrawal.Result.WRONG_ACCOUNT, new ConsentWithdrawal(queue, wrong).send("https://example.com", "token", "child", false));
        assertEquals(1, wrong.count);
        var expired = new Factory(new Connection(401, ""));
        assertEquals(ConsentWithdrawal.Result.SESSION_EXPIRED, new ConsentWithdrawal(queue, expired).send("https://example.com", "token", "child", false));
        assertTrue(queue.withdrawalPending());
    }
    @Test public void retryReusesSameKeyAndBody() throws Exception {
        ActivityQueue queue = new ActivityQueue(java.nio.file.Files.createTempDirectory("consent"));
        String id = queue.requestWithdrawal();
        String me = "{\"id\":\"child\",\"role\":\"child\"}";
        var first = new Factory(new Connection(200, me), new Connection(503, ""));
        assertEquals(ConsentWithdrawal.Result.RETRY, new ConsentWithdrawal(queue, first).send("https://example.com", "token", "child", false));
        var retry = new Factory(new Connection(200, me), new Connection(200, "{\"activeScopes\":[]}"));
        assertEquals(ConsentWithdrawal.Result.ACKNOWLEDGED, new ConsentWithdrawal(queue, retry).send("https://example.com", "token", "child", false));
        assertEquals(id, first.used[1].getRequestProperty("Idempotency-Key"));
        assertEquals(id, retry.used[1].getRequestProperty("Idempotency-Key"));
        assertEquals(first.used[1].sent.toString("UTF-8"), retry.used[1].sent.toString("UTF-8"));
    }
    @Test public void failuresAndUnconfirmedScopeRemainPending() throws Exception {
        ActivityQueue queue = new ActivityQueue(java.nio.file.Files.createTempDirectory("consent"));
        queue.requestWithdrawal();
        var unavailable = new Factory(new Connection(503, ""));
        assertEquals(ConsentWithdrawal.Result.RETRY, new ConsentWithdrawal(queue, unavailable).send("https://example.com", "token", "child", false));
        var notRevoked = new Factory(new Connection(200, "{\"id\":\"child\",\"role\":\"child\"}"), new Connection(200, "{\"activeScopes\":[\"usage\"]}"));
        assertEquals(ConsentWithdrawal.Result.RETRY, new ConsentWithdrawal(queue, notRevoked).send("https://example.com", "token", "child", false));
        assertTrue(queue.withdrawalPending());
    }
    static final class Factory implements ConsentWithdrawal.Connections {
        final ArrayDeque<Connection> pending = new ArrayDeque<>();
        final Connection[] used = new Connection[2]; int count;
        Factory(Connection... items) { for (Connection item : items) pending.add(item); }
        public HttpURLConnection open(URL url) { Connection c = pending.remove(); used[count++] = c; return c; }
    }
    static final class Connection extends HttpURLConnection {
        final int status; final String body; final ByteArrayOutputStream sent = new ByteArrayOutputStream();
        Connection(int status, String body) throws MalformedURLException { super(new URL("https://example.com")); this.status = status; this.body = body; }
        public void connect() {}
        public void disconnect() {}
        public boolean usingProxy() { return false; }
        public int getResponseCode() { return status; }
        public InputStream getInputStream() { return new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8)); }
        public OutputStream getOutputStream() { return sent; }
    }
}
