package kr.icare.icare_home;

import android.app.AppOpsManager;
import android.app.usage.UsageEvents;
import android.app.usage.UsageStatsManager;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.Process;
import android.os.UserManager;
import android.provider.Settings;

import java.time.DateTimeException;
import java.time.Instant;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

final class DeviceBridgePlugin implements MethodChannel.MethodCallHandler, AutoCloseable {
    private final Context context;
    private final MethodChannel channel;
    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile boolean closed;

    DeviceBridgePlugin(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        channel = new MethodChannel(messenger, "icare/device/v1");
        channel.setMethodCallHandler(this);
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "getCapabilities": {
                Map<String, Object> response = new LinkedHashMap<>();
                response.put("platform", "android");
                response.put("sdkInt", Build.VERSION.SDK_INT);
                response.put("usageAccess", hasUsageAccess());
                response.put("usageQuerySupported", true);
                response.put("enforcement", "unsupported");
                result.success(response);
                break;
            }
            case "openUsageAccessSettings":
                openSettings(Settings.ACTION_USAGE_ACCESS_SETTINGS, null, result);
                break;
            case "openSystemUsageSettings":
                openSettings(Settings.ACTION_SETTINGS, "SYSTEM_USAGE_SETTINGS_UNAVAILABLE", result);
                break;
            case "getCollectionStatus": {
                Map<String, Object> response = new LinkedHashMap<>();
                response.put("enabled", false);
                response.put("pendingBatches", 0);
                response.put("lastError", "UNSUPPORTED");
                result.success(response);
                break;
            }
            case "queryDailyUsage":
                queryDailyUsage(call, result);
                break;
            case "getCollectionPeriods": {
                ZoneId zone = ZoneId.systemDefault();
                List<Map<String, Object>> periods = new ArrayList<>();
                for (CollectionPeriods.Period period : CollectionPeriods.recentDays(Instant.now(), zone)) {
                    Map<String, Object> item = new LinkedHashMap<>();
                    item.put("fromUtcMs", period.from.toEpochMilli());
                    item.put("toUtcMs", period.to.toEpochMilli());
                    periods.add(item);
                }
                Map<String, Object> response = new LinkedHashMap<>();
                response.put("status", "ok");
                response.put("timeZone", zone.getId());
                response.put("periods", periods);
                result.success(response);
                break;
            }
            default:
                result.notImplemented();
        }
    }

    private boolean hasUsageAccess() {
        AppOpsManager ops = (AppOpsManager) context.getSystemService(Context.APP_OPS_SERVICE);
        return ops != null && ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(), context.getPackageName()) == AppOpsManager.MODE_ALLOWED;
    }

    private void openSettings(String action, String reason, MethodChannel.Result result) {
        Map<String, Object> response = new LinkedHashMap<>();
        try {
            Intent intent = new Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(intent);
            response.put("opened", true);
            if (reason != null) response.put("reason", reason);
        } catch (RuntimeException error) {
            response.put("opened", false);
            response.put("reason", "UNSUPPORTED");
        }
        result.success(response);
    }

    private void queryDailyUsage(MethodCall call, MethodChannel.Result result) {
        Object fromValue = call.argument("fromUtcMs");
        Object toValue = call.argument("toUtcMs");
        Object zoneValue = call.argument("timeZone");
        if (!(fromValue instanceof Number) || !(toValue instanceof Number) || !(zoneValue instanceof String)) {
            result.error("INVALID_RANGE", null, null);
            return;
        }
        long from = ((Number) fromValue).longValue();
        long to = ((Number) toValue).longValue();
        if (from < 0 || from >= to || to > System.currentTimeMillis() || to - from > 7L * 24 * 60 * 60 * 1000) {
            result.error("INVALID_RANGE", null, null);
            return;
        }
        final ZoneId zone;
        try {
            zone = ZoneId.of((String) zoneValue);
        } catch (DateTimeException error) {
            result.error("INVALID_RANGE", null, null);
            return;
        }
        if (!hasUsageAccess()) {
            result.error("PERMISSION_REQUIRED", null, null);
            return;
        }
        UserManager users = (UserManager) context.getSystemService(Context.USER_SERVICE);
        if (users == null || !users.isUserUnlocked()) {
            result.error("OS_DATA_UNAVAILABLE", null, null);
            return;
        }
        executor.execute(() -> {
            try {
                UsageStatsManager manager = (UsageStatsManager) context.getSystemService(Context.USAGE_STATS_SERVICE);
                UsageEvents usageEvents = manager == null ? null : manager.queryEvents(from, to);
                if (!hasUsageAccess()) {
                    finishError(result, "PERMISSION_REVOKED");
                    return;
                }
                if (usageEvents == null) {
                    finishError(result, "OS_DATA_UNAVAILABLE");
                    return;
                }
                List<UsageIntervals.Event> events = new ArrayList<>();
                UsageEvents.Event event = new UsageEvents.Event();
                while (usageEvents.hasNextEvent() && usageEvents.getNextEvent(event)) {
                    int type = event.getEventType();
                    if (type == UsageEvents.Event.DEVICE_SHUTDOWN || type == UsageEvents.Event.SCREEN_NON_INTERACTIVE) {
                        events.add(UsageIntervals.Event.reset(event.getTimeStamp()));
                    } else if (type == UsageEvents.Event.ACTIVITY_RESUMED || type == UsageEvents.Event.ACTIVITY_PAUSED) {
                        events.add(new UsageIntervals.Event(event.getTimeStamp(), event.getPackageName(), event.getClassName(), type == UsageEvents.Event.ACTIVITY_RESUMED));
                    }
                }
                UsageIntervals.Result data = UsageIntervals.aggregate(events, from, to, zone);
                Map<String, Object> period = new LinkedHashMap<>();
                period.put("fromUtcMs", from);
                period.put("toUtcMs", to);
                period.put("timeZone", zone.getId());
                Map<String, Object> response = new LinkedHashMap<>();
                response.put("status", "ok");
                response.put("period", period);
                response.put("rows", data.rows);
                response.put("quality", data.missingIntervals.isEmpty() ? "estimated" : "partial");
                response.put("missingIntervals", data.missingIntervals);
                finishSuccess(result, response);
            } catch (SecurityException error) {
                finishError(result, "PERMISSION_REVOKED");
            } catch (RuntimeException error) {
                finishError(result, "IO_ERROR");
            }
        });
    }

    private void finishSuccess(MethodChannel.Result result, Map<String, Object> response) {
        main.post(() -> { if (!closed) result.success(response); });
    }

    private void finishError(MethodChannel.Result result, String code) {
        main.post(() -> { if (!closed) result.error(code, null, null); });
    }

    @Override public void close() {
        closed = true;
        channel.setMethodCallHandler(null);
        executor.shutdownNow();
    }
}
