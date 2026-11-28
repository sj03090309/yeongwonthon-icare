package kr.icare.icare_home;

import org.json.JSONException;
import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicBoolean;

/** Sends one persisted batch. The token is held only for this call. */
final class ActivityHttpCall implements ActivityUpload.Call {
    static final class HttpFailure extends IOException {
        final int status;
        HttpFailure(int status) { super("activity upload returned HTTP " + status); this.status = status; }
    }
    private final HttpURLConnection connection;
    private final String token, batchId;
    private final AtomicBoolean cancelled = new AtomicBoolean();

    static ActivityHttpCall create(String base, String token, String batchId, boolean allowCleartext) throws IOException {
        URI uri;
        try { uri = URI.create(base); }
        catch (IllegalArgumentException error) { throw new IOException("invalid API address", error); }
        if (uri.getHost() == null || uri.getUserInfo() != null || uri.getQuery() != null || uri.getFragment() != null ||
            !("https".equalsIgnoreCase(uri.getScheme()) || (allowCleartext && "http".equalsIgnoreCase(uri.getScheme()))))
            throw new IOException("invalid API address");
        URL endpoint = uri.resolve("/v1/activity/batches").toURL();
        return new ActivityHttpCall((HttpURLConnection) endpoint.openConnection(), token, batchId);
    }
    ActivityHttpCall(HttpURLConnection connection, String token, String batchId) {
        if (token == null || token.isEmpty() || batchId == null || batchId.isEmpty()) throw new IllegalArgumentException("missing credentials or batch ID");
        this.connection = connection;
        this.token = token;
        this.batchId = batchId;
    }
    @Override public boolean execute(String payload) throws IOException {
        try {
            checkCancelled();
            connection.setInstanceFollowRedirects(false);
            connection.setRequestMethod("POST");
            connection.setConnectTimeout(15000);
            connection.setReadTimeout(15000);
            connection.setRequestProperty("Authorization", "Bearer " + token);
            connection.setRequestProperty("Content-Type", "application/json");
            connection.setDoOutput(true);
            byte[] bytes = payload.getBytes(StandardCharsets.UTF_8);
            connection.setFixedLengthStreamingMode(bytes.length);
            checkCancelled();
            try (OutputStream out = connection.getOutputStream()) {
                checkCancelled();
                out.write(bytes);
            }
            checkCancelled();
            int status = connection.getResponseCode();
            if (status != 200) throw new HttpFailure(status);
            ByteArrayOutputStream body = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] buffer = new byte[4096];
                int count;
                while ((count = in.read(buffer)) != -1) {
                    checkCancelled();
                    if (body.size() + count > 65536) throw new IOException("activity response too large");
                    body.write(buffer, 0, count);
                }
            }
            checkCancelled();
            try {
                JSONObject result = new JSONObject(body.toString("UTF-8"));
                return Boolean.TRUE.equals(result.opt("accepted")) && batchId.equals(result.opt("batchId"));
            } catch (JSONException error) { return false; }
        } finally {
            connection.disconnect();
        }
    }
    @Override public void cancel() {
        cancelled.set(true);
        connection.disconnect();
    }
    private void checkCancelled() throws IOException {
        if (cancelled.get()) throw new IOException("activity upload cancelled");
    }
}
