package kr.icare.icare_home;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;

/** Sends queued snapshots under the same cancellation gate as withdrawal. */
final class ActivitySender {
    enum Result { SENT, RETRY, SESSION_EXPIRED, WRONG_ACCOUNT, CONSENT_REQUIRED, REJECTED, REVOKED, BUSY }
    interface Connections { HttpURLConnection open(URL url) throws IOException; }
    private final ActivityQueue queue;
    private final ActivityUpload upload;
    private final Connections connections;

    ActivitySender(ActivityQueue queue) { this(queue, url -> (HttpURLConnection) url.openConnection()); }
    ActivitySender(ActivityQueue queue, Connections connections) {
        this.queue = queue;
        this.upload = new ActivityUpload(queue);
        this.connections = connections;
    }

    Result send(String base, String token, String childId, boolean allowCleartext) throws IOException {
        if (token == null || token.isEmpty() || childId == null || childId.isEmpty()) return Result.SESSION_EXPIRED;
        URI uri;
        try { uri = URI.create(base); } catch (RuntimeException error) { return Result.REJECTED; }
        if (uri.getHost() == null || uri.getUserInfo() != null || uri.getQuery() != null || uri.getFragment() != null ||
            !("https".equalsIgnoreCase(uri.getScheme()) || (allowCleartext && "http".equalsIgnoreCase(uri.getScheme())))) return Result.REJECTED;
        boolean rejected = false;
        for (ActivityQueue.Entry entry : queue.entries()) {
            Request call = new Request(uri, token, childId, entry.batchId);
            ActivityUpload.Result outcome;
            try { outcome = upload.send(entry, call); }
            catch (IOException error) { return Result.RETRY; }
            switch (outcome) {
                case ACCEPTED: break;
                case REVOKED: return Result.REVOKED;
                case BUSY: return Result.BUSY;
                default:
                    if (call.result == Result.REJECTED) {
                        if (call.permanentlyRejected) queue.acknowledge(entry.batchId, entry.receipt);
                        rejected = true;
                        break;
                    }
                    return call.result;
            }
        }
        return rejected ? Result.REJECTED : Result.SENT;
    }

    private final class Request implements ActivityUpload.Call {
        final URI base;
        final String token, childId, batchId;
        private boolean cancelled;
        private HttpURLConnection active;
        Result result = Result.RETRY;
        boolean permanentlyRejected;
        Request(URI base, String token, String childId, String batchId) {
            this.base = base; this.token = token; this.childId = childId; this.batchId = batchId;
        }
        @Override public boolean execute(String payload) throws IOException {
            try {
                Reply me = request(base.resolve("/v1/me").toURL(), null);
                result = classify(me.status);
                if (result != null) return false;
                JSONObject profile = new JSONObject(me.body);
                if (!childId.equals(profile.opt("id")) || !"child".equals(profile.opt("role"))) {
                    result = Result.WRONG_ACCOUNT; return false;
                }
                JSONArray scopes = profile.optJSONArray("scopes");
                boolean consent = false;
                if (scopes != null) for (int i = 0; i < scopes.length(); i++) if ("usage".equals(scopes.optString(i))) consent = true;
                if (profile.optJSONObject("family") == null || !consent) { result = Result.CONSENT_REQUIRED; return false; }
                Reply response = request(base.resolve("/v1/activity/batches").toURL(), payload);
                result = classify(response.status);
                if (response.status == 409 || response.status == 422) {
                    try {
                        JSONObject error = new JSONObject(response.body).optJSONObject("error");
                        String code = error == null ? "" : error.optString("code");
                        if (response.status == 422 && "FUTURE_PERIOD".equals(code)) result = Result.RETRY;
                        permanentlyRejected = ActivityHttpCall.permanentlyRejected(response.status, response.body);
                    } catch (JSONException ignored) { /* Preserve unrecognized responses. */ }
                }
                if (result != null) return false;
                JSONObject receipt = new JSONObject(response.body);
                if (!receipt.optBoolean("accepted", false) || !batchId.equals(receipt.optString("batchId"))) {
                    result = Result.RETRY; return false;
                }
                result = Result.SENT;
                return true;
            } catch (JSONException error) { result = Result.RETRY; return false; }
        }
        @Override public synchronized void cancel() {
            cancelled = true;
            if (active != null) active.disconnect();
        }
        private Reply request(URL url, String body) throws IOException {
            HttpURLConnection connection = connections.open(url);
            synchronized (this) {
                if (cancelled) { connection.disconnect(); throw new IOException("cancelled"); }
                active = connection;
            }
            try {
                connection.setInstanceFollowRedirects(false);
                connection.setConnectTimeout(15000); connection.setReadTimeout(15000);
                connection.setRequestProperty("Authorization", "Bearer " + token);
                if (body != null) {
                    connection.setRequestMethod("POST");
                    connection.setRequestProperty("Content-Type", "application/json");
                    connection.setDoOutput(true);
                    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
                    connection.setFixedLengthStreamingMode(bytes.length);
                    try (OutputStream out = connection.getOutputStream()) { out.write(bytes); }
                }
                int status = connection.getResponseCode();
                ByteArrayOutputStream data = new ByteArrayOutputStream();
                InputStream response = status == 200 ? connection.getInputStream() : connection.getErrorStream();
                if (response == null) return new Reply(status, "");
                try (InputStream in = response) {
                    byte[] buffer = new byte[4096]; int length;
                    while ((length = in.read(buffer)) != -1) {
                        if (data.size() + length > 65536) throw new IOException("response too large");
                        data.write(buffer, 0, length);
                    }
                }
                return new Reply(status, data.toString("UTF-8"));
            } finally {
                synchronized (this) { if (active == connection) active = null; }
                connection.disconnect();
            }
        }
    }
    private static Result classify(int status) {
        if (status == 200) return null;
        if (status == 401) return Result.SESSION_EXPIRED;
        if (status == 403) return Result.CONSENT_REQUIRED;
        if (status == 429 || status >= 500) return Result.RETRY;
        return Result.REJECTED;
    }
    private static final class Reply {
        final int status; final String body;
        Reply(int status, String body) { this.status = status; this.body = body; }
    }
}
