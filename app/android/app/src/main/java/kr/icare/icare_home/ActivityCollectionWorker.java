package kr.icare.icare_home;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import androidx.annotation.NonNull;
import androidx.work.Worker;
import androidx.work.WorkerParameters;
import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.plugin.common.MethodChannel;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Runs the same Dart collector without requiring an Activity. */
public final class ActivityCollectionWorker extends Worker {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final CountDownLatch finished = new CountDownLatch(1);
    private final AtomicBoolean success = new AtomicBoolean();
    private FlutterEngine engine;
    private DeviceBridgePlugin device;
    private CollectionBridgePlugin collection;
    private AppPolicyPlugin policy;
    private MethodChannel completion;

    public ActivityCollectionWorker(@NonNull Context context, @NonNull WorkerParameters parameters) {
        super(context, parameters);
    }
    @NonNull @Override public Result doWork() {
        String base = getInputData().getString("base"), child = getInputData().getString("childId"), scope = getInputData().getString("scope");
        if (base == null || child == null || scope == null || base.isEmpty() || child.isEmpty() || !scope.matches("[0-9a-f]{64}")) return Result.failure();
        main.post(() -> start(base, child, scope));
        try { finished.await(8, TimeUnit.MINUTES); }
        catch (InterruptedException error) { Thread.currentThread().interrupt(); }
        main.post(this::destroy);
        return success.get() && !isStopped() ? Result.success() : Result.retry();
    }
    private void start(String base, String child, String scope) {
        if (isStopped()) { finished.countDown(); return; }
        try {
            FlutterLoader loader = FlutterInjector.instance().flutterLoader();
            loader.startInitialization(getApplicationContext());
            loader.ensureInitializationComplete(getApplicationContext(), null);
            engine = new FlutterEngine(getApplicationContext());
            device = new DeviceBridgePlugin(getApplicationContext(), engine.getDartExecutor().getBinaryMessenger());
            collection = new CollectionBridgePlugin(getApplicationContext(), engine.getDartExecutor().getBinaryMessenger());
            policy = new AppPolicyPlugin(getApplicationContext(), engine.getDartExecutor().getBinaryMessenger());
            completion = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "icare/collection-worker");
            completion.setMethodCallHandler((call, result) -> {
                if (!"complete".equals(call.method)) { result.notImplemented(); return; }
                success.set(Boolean.TRUE.equals(call.arguments));
                result.success(null);
                finished.countDown();
            });
            engine.getDartExecutor().executeDartEntrypoint(
                new DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "collectionWorker"), Arrays.asList(base, child, scope));
        } catch (RuntimeException error) { finished.countDown(); }
    }
    private void destroy() {
        if (completion != null) { completion.setMethodCallHandler(null); completion = null; }
        if (device != null) { device.close(); device = null; }
        if (collection != null) { collection.close(); collection = null; }
        if (policy != null) { policy.close(); policy = null; }
        if (engine != null) { engine.destroy(); engine = null; }
    }
    @Override public void onStopped() {
        super.onStopped();
        finished.countDown();
        main.post(this::destroy);
    }
}
