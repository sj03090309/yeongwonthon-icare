package kr.icare.icare_home;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Single-process queue; create under app-private noBackupFilesDir.
 * A caller must keep the returned consent epoch with a collection and pass it
 * to enqueue. Only acknowledge a receipt after the server accepts that batch.
 * This store does not cancel in-flight uploads or synchronize server consent.
 */
final class ActivityQueue {
    enum EnqueueResult { QUEUED, DUPLICATE, DISABLED }
    private static final Map<Path, Object> LOCKS = new ConcurrentHashMap<>();
    private static final int MAX_ENTRIES = 100;
    private static final int MAX_VALUE_BYTES = 2 * 1024 * 1024;
    private static final long MAX_FILE_BYTES = 16L * 1024 * 1024;
    private final Path directory;
    private final Path file;
    private final Object lock;

    static final class Entry {
        final String batchId, payload, receipt;
        Entry(String batchId, String payload, String receipt) {
            this.batchId = batchId;
            this.payload = payload;
            this.receipt = receipt;
        }
    }
    private static final class State {
        boolean enabled;
        String epoch = "";
        String withdrawal = "";
        final List<Entry> entries = new ArrayList<>();
    }

    ActivityQueue(Path directory) throws IOException {
        Files.createDirectories(directory);
        this.directory = directory.toRealPath();
        file = this.directory.resolve("activity-queue");
        lock = LOCKS.computeIfAbsent(file, ignored -> new Object());
        synchronized (lock) { clearInterruptedWrites(); }
    }

    Path scope() { return file; }
    boolean enabled() throws IOException { synchronized (lock) { return read().enabled; } }
    String epoch() throws IOException { synchronized (lock) { return read().epoch; } }
    <T> T withActiveEpoch(String epoch, java.util.function.Supplier<T> operation) throws IOException {
        synchronized (lock) {
            State state = read();
            if (epoch == null || epoch.isEmpty() || !state.enabled || !state.epoch.equals(epoch)) return null;
            return operation.get();
        }
    }
    String enable() throws IOException {
        synchronized (lock) {
            State state = read();
            if (!state.withdrawal.isEmpty()) throw new IllegalStateException("withdrawal pending");
            if (!state.enabled) {
                state.enabled = true;
                state.epoch = UUID.randomUUID().toString();
                write(state);
            }
            return state.epoch;
        }
    }
    void disable() throws IOException {
        synchronized (lock) {
            State state = read();
            state.enabled = false;
            state.epoch = "";
            state.entries.clear();
            write(state);
            clearInterruptedWrites();
        }
    }
    String requestWithdrawal() throws IOException {
        synchronized (lock) {
            State state = read();
            state.enabled = false;
            state.epoch = "";
            state.entries.clear();
            if (state.withdrawal.isEmpty()) state.withdrawal = UUID.randomUUID().toString();
            write(state);
            clearInterruptedWrites();
            return state.withdrawal;
        }
    }
    boolean withdrawalPending() throws IOException {
        synchronized (lock) { return !read().withdrawal.isEmpty(); }
    }
    String withdrawalId() throws IOException {
        synchronized (lock) { return read().withdrawal; }
    }
    boolean acknowledgeWithdrawal(String id) throws IOException {
        synchronized (lock) {
            State state = read();
            if (state.withdrawal.isEmpty() || !state.withdrawal.equals(id)) return false;
            state.withdrawal = "";
            write(state);
            return true;
        }
    }
    boolean enqueue(String epoch, String batchId, String payload) throws IOException {
        return enqueueResult(epoch, batchId, payload) == EnqueueResult.QUEUED;
    }
    EnqueueResult enqueueResult(String epoch, String batchId, String payload) throws IOException {
        if (epoch == null || batchId == null || batchId.isEmpty() || payload == null || payload.isEmpty())
            throw new IllegalArgumentException("invalid batch");
        synchronized (lock) {
            State state = read();
            if (!state.enabled || !state.epoch.equals(epoch)) return EnqueueResult.DISABLED;
            for (Entry entry : state.entries) {
                if (entry.batchId.equals(batchId)) {
                    if (!entry.payload.equals(payload)) throw new IllegalArgumentException("batch ID conflict");
                    return EnqueueResult.DUPLICATE;
                }
            }
            if (state.entries.size() >= MAX_ENTRIES) throw new IOException("activity queue full");
            state.entries.add(new Entry(batchId, payload, UUID.randomUUID().toString()));
            write(state);
            return EnqueueResult.QUEUED;
        }
    }
    List<Entry> entries() throws IOException {
        synchronized (lock) { return Collections.unmodifiableList(read().entries); }
    }
    List<Entry> entries(String epoch) throws IOException {
        synchronized (lock) {
            State state = read();
            if (!state.enabled || !state.epoch.equals(epoch)) return Collections.emptyList();
            return Collections.unmodifiableList(state.entries);
        }
    }
    boolean acknowledge(String batchId, String receipt) throws IOException {
        synchronized (lock) {
            State state = read();
            boolean removed = state.entries.removeIf(e -> e.batchId.equals(batchId) && e.receipt.equals(receipt));
            if (removed) write(state);
            return removed;
        }
    }
    private void clearInterruptedWrites() throws IOException {
        try (DirectoryStream<Path> files = Files.newDirectoryStream(directory, ".activity-queue-*.tmp")) {
            for (Path path : files) Files.deleteIfExists(path);
        }
    }
    private State read() throws IOException {
        if (!Files.exists(file)) return new State();
        if (Files.size(file) > MAX_FILE_BYTES) throw new IOException("activity queue too large");
        State state = new State();
        try (DataInputStream in = new DataInputStream(new BufferedInputStream(Files.newInputStream(file)))) {
            state.enabled = in.readBoolean();
            state.epoch = readString(in);
            state.withdrawal = readString(in);
            int count = in.readInt();
            if (count < 0 || count > MAX_ENTRIES || (state.enabled && (state.epoch.isEmpty() || !state.withdrawal.isEmpty())) || (!state.enabled && count != 0))
                throw new IOException("invalid activity queue");
            for (int i = 0; i < count; i++) state.entries.add(new Entry(readString(in), readString(in), readString(in)));
            if (in.read() != -1) throw new IOException("invalid activity queue");
        }
        return state;
    }
    private static String readString(DataInputStream in) throws IOException {
        int size = in.readInt();
        if (size < 0 || size > MAX_VALUE_BYTES) throw new IOException("invalid activity queue value");
        byte[] bytes = new byte[size];
        in.readFully(bytes);
        return new String(bytes, StandardCharsets.UTF_8);
    }
    private static void writeString(DataOutputStream out, String value) throws IOException {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > MAX_VALUE_BYTES) throw new IOException("activity queue value too large");
        out.writeInt(bytes.length);
        out.write(bytes);
    }
    private void write(State state) throws IOException {
        Path temp = Files.createTempFile(directory, ".activity-queue-", ".tmp");
        try {
            try (FileOutputStream stream = new FileOutputStream(temp.toFile());
                 DataOutputStream out = new DataOutputStream(new BufferedOutputStream(stream))) {
                out.writeBoolean(state.enabled);
                writeString(out, state.epoch);
                writeString(out, state.withdrawal);
                out.writeInt(state.entries.size());
                for (Entry entry : state.entries) {
                    writeString(out, entry.batchId);
                    writeString(out, entry.payload);
                    writeString(out, entry.receipt);
                }
                out.flush();
                stream.getFD().sync();
            }
            if (Files.size(temp) > MAX_FILE_BYTES) throw new IOException("activity queue too large");
            Files.move(temp, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(temp);
        }
    }
}
