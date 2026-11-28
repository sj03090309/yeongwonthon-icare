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
    String enable() throws IOException {
        synchronized (lock) {
            State state = read();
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
            State state = new State();
            write(state);
            clearInterruptedWrites();
        }
    }
    boolean enqueue(String epoch, String batchId, String payload) throws IOException {
        if (epoch == null || batchId == null || batchId.isEmpty() || payload == null || payload.isEmpty())
            throw new IllegalArgumentException("invalid batch");
        synchronized (lock) {
            State state = read();
            if (!state.enabled || !state.epoch.equals(epoch)) return false;
            for (Entry entry : state.entries) {
                if (entry.batchId.equals(batchId)) {
                    if (!entry.payload.equals(payload)) throw new IllegalArgumentException("batch ID conflict");
                    return false;
                }
            }
            if (state.entries.size() >= MAX_ENTRIES) throw new IOException("activity queue full");
            state.entries.add(new Entry(batchId, payload, UUID.randomUUID().toString()));
            write(state);
            return true;
        }
    }
    List<Entry> entries() throws IOException {
        synchronized (lock) { return Collections.unmodifiableList(read().entries); }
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
        State state = new State();
        if (!Files.exists(file)) return state;
        if (Files.size(file) > MAX_FILE_BYTES) throw new IOException("activity queue too large");
        try (DataInputStream in = new DataInputStream(new BufferedInputStream(Files.newInputStream(file)))) {
            state.enabled = in.readBoolean();
            state.epoch = readString(in);
            int count = in.readInt();
            if (count < 0 || count > MAX_ENTRIES || (state.enabled && state.epoch.isEmpty()) || (!state.enabled && count != 0))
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
