package kr.icare.icare_home;

import org.junit.Test;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import static org.junit.Assert.*;

public class ActivityHttpCallTest {
    @Test public void sendsExactPayloadAndChecksServerAcceptance() throws Exception {
        FakeConnection connection = new FakeConnection(200, "{\"accepted\":true,\"batchId\":\"batch\"}");
        ActivityHttpCall call = new ActivityHttpCall(connection, "token", "batch");
        assertTrue(call.execute("{exact}"));
        assertEquals("{exact}", connection.sent.toString("UTF-8"));
        assertEquals("Bearer token", connection.getRequestProperty("Authorization"));
        assertFalse(connection.getInstanceFollowRedirects());
    }
    @Test public void rejectsWrongOrMalformedAcknowledgement() throws Exception {
        assertFalse(new ActivityHttpCall(new FakeConnection(200, "{\"accepted\":true,\"batchId\":\"other\"}"), "token", "batch").execute("{}"));
        assertFalse(new ActivityHttpCall(new FakeConnection(200, "not json"), "token", "batch").execute("{}"));
        assertFalse(new ActivityHttpCall(new FakeConnection(200, "{\"accepted\":false,\"batchId\":\"batch\"}"), "token", "batch").execute("{}"));
    }
    @Test public void preservesHttpFailureAndNeverStartsCancelledCall() throws Exception {
        FakeConnection forbidden = new FakeConnection(403, "{}");
        ActivityHttpCall.HttpFailure failure = assertThrows(ActivityHttpCall.HttpFailure.class, () -> new ActivityHttpCall(forbidden, "token", "batch").execute("{}"));
        assertEquals(403, failure.status);
        FakeConnection connection = new FakeConnection(200, "{}");
        ActivityHttpCall call = new ActivityHttpCall(connection, "token", "batch");
        call.cancel();
        assertThrows(IOException.class, () -> call.execute("{}"));
        assertEquals(0, connection.sent.size());
    }
    static final class FakeConnection extends HttpURLConnection {
        final ByteArrayOutputStream sent = new ByteArrayOutputStream();
        final int code; final String response;
        FakeConnection(int code, String response) throws MalformedURLException { super(new URL("https://example.com/v1/activity/batches")); this.code = code; this.response = response; }
        public void connect() {}
        public void disconnect() {}
        public boolean usingProxy() { return false; }
        public OutputStream getOutputStream() { return sent; }
        public int getResponseCode() { return code; }
        public InputStream getInputStream() { return new ByteArrayInputStream(response.getBytes(StandardCharsets.UTF_8)); }
    }
}
