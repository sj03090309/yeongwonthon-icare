package kr.icare.icare_home;

import java.io.IOException;
import java.nio.file.Path;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/** Coordinates one upload per queue with consent withdrawal in this process. */
final class ActivityUpload {
    interface Call {
        // Return true only after the server confirms acceptance of this exact payload.
        boolean execute(String payload) throws IOException;
        // Must prevent a not-yet-started request and interrupt an in-progress request.
        void cancel();
    }
    enum Result { ACCEPTED, RETRY, REVOKED, BUSY }
    private static final class Gate { Call active; boolean blocked; boolean withdrawing; }
    private static final Map<Path, Gate> GATES = new ConcurrentHashMap<>();
    private final ActivityQueue queue;
    private final Gate gate;

    ActivityUpload(ActivityQueue queue) {
        this.queue = queue;
        gate = GATES.computeIfAbsent(queue.scope(), ignored -> new Gate());
    }

    Result send(ActivityQueue.Entry entry, Call call) throws IOException {
        synchronized (gate) {
            if (gate.active != null) return Result.BUSY;
            if (gate.blocked || !queue.enabled() || !contains(entry)) return Result.REVOKED;
            gate.active = call;
        }
        try {
            final boolean accepted;
            try {
                accepted = call.execute(entry.payload);
            } catch (IOException error) {
                synchronized (gate) {
                    if (gate.blocked || !queue.enabled() || !contains(entry)) return Result.REVOKED;
                }
                throw error;
            }
            synchronized (gate) {
                if (gate.blocked || !queue.enabled() || !contains(entry)) return Result.REVOKED;
                if (!accepted) return Result.RETRY;
                return queue.acknowledge(entry.batchId, entry.receipt) ? Result.ACCEPTED : Result.REVOKED;
            }
        } finally {
            synchronized (gate) {
                if (gate.active == call) gate.active = null;
            }
        }
    }
    String enable() throws IOException {
        synchronized (gate) {
            if (gate.withdrawing) throw new IllegalStateException("withdrawal in progress");
            String epoch = queue.enable();
            gate.blocked = false;
            return epoch;
        }
    }

    void disable() throws IOException {
        synchronized (gate) {
            gate.blocked = true;
            try {
                if (gate.active != null) gate.active.cancel();
            } finally {
                queue.disable();
            }
        }
    }

    boolean disableIfEpoch(String epoch) throws IOException {
        synchronized (gate) {
            if (epoch == null || epoch.isEmpty() || !epoch.equals(queue.epoch())) return false;
            disable();
            return true;
        }
    }

    String withdraw() throws IOException {
        synchronized (gate) {
            gate.blocked = true;
            String request;
            try {
                if (gate.active != null) gate.active.cancel();
            } finally {
                request = queue.requestWithdrawal();
            }
            return request;
        }
    }
    boolean beginWithdrawal(String id) throws IOException {
        synchronized (gate) {
            if (gate.withdrawing || id.isEmpty() || !id.equals(queue.withdrawalId())) return false;
            gate.withdrawing = true;
            return true;
        }
    }

    boolean finishWithdrawal(String id, boolean accepted) throws IOException {
        synchronized (gate) {
            try {
                return accepted && queue.acknowledgeWithdrawal(id);
            } finally {
                gate.withdrawing = false;
            }
        }
    }
    private boolean contains(ActivityQueue.Entry wanted) throws IOException {
        for (ActivityQueue.Entry entry : queue.entries())
            if (entry.batchId.equals(wanted.batchId) && entry.receipt.equals(wanted.receipt) && entry.payload.equals(wanted.payload)) return true;
        return false;
    }
}
