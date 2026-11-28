package kr.icare.icare_home;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;

/** Retries one durable consent withdrawal using an ephemeral child session. */
final class ConsentWithdrawal {
    enum Result { ACKNOWLEDGED, RETRY, SESSION_EXPIRED, WRONG_ACCOUNT, REJECTED, NO_PENDING, BUSY }
    interface Connections { HttpURLConnection open(URL url) throws IOException; }
    private final ActivityQueue queue;
    private final ActivityUpload upload;
    private final Connections connections;
    ConsentWithdrawal(ActivityQueue queue) { this(queue, url -> (HttpURLConnection) url.openConnection()); }
    ConsentWithdrawal(ActivityQueue queue, Connections connections) {
        this.queue = queue; this.upload = new ActivityUpload(queue); this.connections = connections;
    }
    Result send(String base, String token, String childId, boolean allowCleartext) throws IOException {
        if (token == null || token.isEmpty() || childId == null || childId.isEmpty()) return Result.SESSION_EXPIRED;
        String id = queue.withdrawalId();
        if (id.isEmpty()) return Result.NO_PENDING;
        if (!upload.beginWithdrawal(id)) return Result.BUSY;
        boolean accepted = false;
        Result result = Result.RETRY;
        try {
            URI uri;
            try { uri = URI.create(base); } catch (IllegalArgumentException error) { return Result.REJECTED; }
            if (uri.getHost() == null || uri.getUserInfo() != null || uri.getQuery() != null || uri.getFragment() != null ||
                !("https".equalsIgnoreCase(uri.getScheme()) || (allowCleartext && "http".equalsIgnoreCase(uri.getScheme())))) return Result.REJECTED;
            Reply me = request(uri.resolve("/v1/me").toURL(), token, null, null);
            result = classify(me.status);
            if (result != null) return result;
            JSONObject profile = new JSONObject(me.body);
            if (!childId.equals(profile.opt("id")) || !"child".equals(profile.opt("role"))) return Result.WRONG_ACCOUNT;
            Reply update = request(uri.resolve("/v1/me/consent").toURL(), token, id,
                "{\"version\":\"v1\",\"scopes\":[\"usage\"],\"enabled\":false}");
            result = classify(update.status);
            if (result != null) return result;
            JSONArray scopes = new JSONObject(update.body).optJSONArray("activeScopes");
            accepted = scopes != null && scopes.length() == 0;
            result = accepted ? Result.ACKNOWLEDGED : Result.RETRY;
        } catch (JSONException | IOException error) { result = Result.RETRY; }
        finally { if (!upload.finishWithdrawal(id, accepted) && accepted) result = Result.RETRY; }
        return result;
    }
    private static Result classify(int status) {
        if (status == 200) return null;
        if (status == 401) return Result.SESSION_EXPIRED;
        if (status == 403) return Result.REJECTED;
        if (status == 429 || status >= 500) return Result.RETRY;
        return Result.REJECTED;
    }
    private static final class Reply {
        final int status; final String body;
        Reply(int status, String body) { this.status = status; this.body = body; }
    }
    private Reply request(URL url, String token, String id, String body) throws IOException {
        HttpURLConnection connection = connections.open(url);
        try {
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(15000); connection.setReadTimeout(15000);
            connection.setRequestProperty("Authorization", "Bearer " + token);
            if (body != null) {
                connection.setRequestMethod("PUT");
                connection.setRequestProperty("Idempotency-Key", id);
                connection.setRequestProperty("Content-Type", "application/json");
                connection.setDoOutput(true);
                byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
                connection.setFixedLengthStreamingMode(bytes.length);
                try (OutputStream out = connection.getOutputStream()) { out.write(bytes); }
            }
            int status = connection.getResponseCode();
            if (status != 200) return new Reply(status, "");
            ByteArrayOutputStream response = new ByteArrayOutputStream();
            try (InputStream in = connection.getInputStream()) {
                byte[] buffer = new byte[4096]; int size;
                while ((size = in.read(buffer)) != -1) {
                    if (response.size() + size > 65536) throw new IOException("consent response too large");
                    response.write(buffer, 0, size);
                }
            }
            return new Reply(status, response.toString("UTF-8"));
        } finally { connection.disconnect(); }
    }
}
