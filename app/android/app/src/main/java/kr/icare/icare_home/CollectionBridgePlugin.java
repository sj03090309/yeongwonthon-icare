package kr.icare.icare_home;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import androidx.work.BackoffPolicy;
import androidx.work.Data;
import androidx.work.ExistingPeriodicWorkPolicy;
import androidx.work.ExistingWorkPolicy;
import androidx.work.OneTimeWorkRequest;
import androidx.work.PeriodicWorkRequest;
import androidx.work.WorkManager;

/** Native durable queue and cancellable transport for each server and child. */
final class CollectionBridgePlugin implements MethodChannel.MethodCallHandler, AutoCloseable {
    private final Context context;
    private final MethodChannel channel;
    private final ExecutorService executor = Executors.newCachedThreadPool();
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile boolean closed;

    CollectionBridgePlugin(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        channel = new MethodChannel(messenger, "icare/collection");
        channel.setMethodCallHandler(this);
    }
    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        executor.execute(() -> {
            try {
                String base = required(call, "base");
                String child = required(call, "childId");
                String scope = required(call, "scope");
                if (!scope.matches("[0-9a-f]{64}")) throw new IllegalArgumentException("invalid scope");
                ActivityQueue queue = new ActivityQueue(scope(scope));
                ActivityUpload upload = new ActivityUpload(queue);
                Object value;
                switch (call.method) {
                    case "status": {
                        Map<String, Object> status = new LinkedHashMap<>();
                        status.put("enabled", queue.enabled());
                        status.put("epoch", queue.epoch());
                        status.put("pendingBatches", queue.entries().size());
                        status.put("withdrawalPending", queue.withdrawalPending());
                        value = status; break;
                    }
                    case "enable": value = upload.enable(); break;
                    case "disable": value = upload.disableIfEpoch(required(call, "epoch")); break;
                    case "enqueue": value = queue.enqueueResult(required(call, "epoch"), required(call, "batchId"), required(call, "payload")).name().toLowerCase(java.util.Locale.ROOT); break;
                    case "withdraw": value = upload.withdraw(); break;
                    case "send":
                        android.app.AppOpsManager ops = (android.app.AppOpsManager) context.getSystemService(Context.APP_OPS_SERVICE);
                        if (ops == null || ops.checkOpNoThrow(android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
                                android.os.Process.myUid(), context.getPackageName()) != android.app.AppOpsManager.MODE_ALLOWED) {
                            value = "PERMISSION_REQUIRED";
                        } else {
                            value = new ActivitySender(queue).send(base, required(call, "token"), child, isDebuggable()).name();
                        }
                        break;
                    case "sendWithdrawal": value = new ConsentWithdrawal(queue).send(base, required(call, "token"), child, isDebuggable()).name(); break;
                    case "schedule": {
                        String key = scope;
                        Data input = new Data.Builder().putString("base", base).putString("childId", child).putString("scope", scope).build();
                        PeriodicWorkRequest periodic = new PeriodicWorkRequest.Builder(ActivityCollectionWorker.class, 15, TimeUnit.MINUTES)
                            .setInputData(input).setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS).build();
                        WorkManager.getInstance(context).enqueueUniquePeriodicWork("icare-periodic-" + key, ExistingPeriodicWorkPolicy.KEEP, periodic);
                        OneTimeWorkRequest immediate = new OneTimeWorkRequest.Builder(ActivityCollectionWorker.class)
                            .setInputData(input).setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS).build();
                        WorkManager.getInstance(context).enqueueUniqueWork("icare-immediate-" + key, ExistingWorkPolicy.KEEP, immediate);
                        value = true; break;
                    }
                    default: main.post(() -> { if (!closed) result.notImplemented(); }); return;
                }
                main.post(() -> { if (!closed) result.success(value); });
            } catch (Exception error) {
                main.post(() -> { if (!closed) result.error("COLLECTION_ERROR", null, null); });
            }
        });
    }
    private static String required(MethodCall call, String key) {
        Object value = call.argument(key);
        if (!(value instanceof String) || ((String) value).isEmpty() || ((String) value).length() > 2 * 1024 * 1024)
            throw new IllegalArgumentException("invalid argument");
        return (String) value;
    }
    private boolean isDebuggable() {
        return (context.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0;
    }
    private Path scope(String scope) {
        return context.getNoBackupFilesDir().toPath().resolve("activity").resolve(scope);
    }
    @Override public void close() {
        closed = true;
        channel.setMethodCallHandler(null);
        executor.shutdownNow();
    }
}
