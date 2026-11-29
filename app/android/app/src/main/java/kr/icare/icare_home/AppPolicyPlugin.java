package kr.icare.icare_home;

import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.telecom.TelecomManager;
import java.nio.charset.StandardCharsets;
import java.io.IOException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Applies remotely supplied policies only on an explicitly managed Android device. */
final class AppPolicyPlugin implements MethodChannel.MethodCallHandler, AutoCloseable {
    private static final Object LOCK = new Object();
    private final Context context;
    private final MethodChannel channel;
    private final DevicePolicyManager dpm;
    private final ComponentName admin;
    private final SharedPreferences preferences;

    AppPolicyPlugin(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        dpm = (DevicePolicyManager) this.context.getSystemService(Context.DEVICE_POLICY_SERVICE);
        admin = new ComponentName(this.context, PolicyAdminReceiver.class);
        preferences = this.context.getSharedPreferences("icare_app_policy", Context.MODE_PRIVATE);
        channel = new MethodChannel(messenger, "icare/app_policy");
        channel.setMethodCallHandler(this);
    }

    private boolean managed() {
        return dpm != null && (dpm.isDeviceOwnerApp(context.getPackageName())
                || dpm.isProfileOwnerApp(context.getPackageName()));
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if ("capability".equals(call.method)) {
            Map<String, Object> response = new LinkedHashMap<>();
            response.put("managed", managed());
            response.put("blockingSupported", managed());
            response.put("timeLimitSupported", false);
            result.success(response);
            return;
        }
        if (!"apply".equals(call.method)) { result.notImplemented(); return; }
        Object value = call.argument("policies");
        if (!(value instanceof List)) { result.error("INVALID_POLICIES", null, null); return; }
        List<Map<String, Object>> policies = new ArrayList<>();
        Set<String> keys = new HashSet<>();
        for (Object item : (List<?>) value) {
            if (!(item instanceof Map)) { result.error("INVALID_POLICIES", null, null); return; }
            Map<?, ?> row = (Map<?, ?>) item;
            Object key = row.get("appKey"), mode = row.get("mode"), limit = row.get("dailyLimitMs");
            if (!(key instanceof String) || !((String) key).matches("[0-9a-f]{64}")
                    || !(mode instanceof String) || !(mode.equals("allow") || mode.equals("block") || mode.equals("limit"))
                    || (mode.equals("limit") && (!(limit instanceof Number) || ((Number) limit).longValue() <= 0))
                    || !keys.add((String) key)) {
                result.error("INVALID_POLICIES", null, null); return;
            }
            Map<String, Object> policy = new LinkedHashMap<>();
            policy.put("appKey", key); policy.put("mode", mode);
            policies.add(policy);
        }
        if (policies.isEmpty() && call.argument("scope") == null && call.argument("epoch") == null) {
            synchronized (LOCK) { result.success(apply(policies)); }
            return;
        }
        Object scope = call.argument("scope"), epoch = call.argument("epoch");
        if (!(scope instanceof String) || !((String) scope).matches("[0-9a-f]{64}")
                || !(epoch instanceof String) || ((String) epoch).isEmpty()) {
            result.error("INVALID_CONSENT", null, null); return;
        }
        try {
            ActivityQueue queue = new ActivityQueue(context.getNoBackupFilesDir().toPath()
                    .resolve("activity").resolve((String) scope));
            Map<String, Object> response = queue.withActiveEpoch((String) epoch, () -> {
                synchronized (LOCK) { return apply(policies); }
            });
            if (response == null) result.error("CONSENT_INACTIVE", null, null);
            else result.success(response);
        } catch (IOException error) { result.error("CONSENT_UNAVAILABLE", null, null); }
    }

    private Map<String, Object> apply(List<Map<String, Object>> policies) {
        Map<String, Object> response = new LinkedHashMap<>();
        List<Map<String, Object>> results = new ArrayList<>();
        response.put("managed", managed());
        response.put("results", results);
        List<String> releaseFailures = new ArrayList<>();
        response.put("releaseFailures", releaseFailures);
        if (!managed()) {
            for (String pkg : preferences.getStringSet("suspended", new HashSet<>())) releaseFailures.add(hash(pkg));
            for (Map<String, Object> policy : policies) results.add(status(policy, "unsupported"));
            return response;
        }

        PackageManager pm = context.getPackageManager();
        Map<String, String> packages = new HashMap<>();
        Set<String> protectedPackages = protectedPackages(pm);
        Intent launch = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
        for (ResolveInfo info : pm.queryIntentActivities(launch, 0)) {
            if (info.activityInfo == null || info.activityInfo.applicationInfo == null) continue;
            ApplicationInfo app = info.activityInfo.applicationInfo;
            if ((app.flags & (ApplicationInfo.FLAG_SYSTEM | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)) != 0)
                protectedPackages.add(app.packageName);
            packages.put(hash(app.packageName), app.packageName);
        }
        Set<String> owned = new HashSet<>(preferences.getStringSet("suspended", new HashSet<>()));
        Set<String> wanted = new HashSet<>();
        for (Map<String, Object> policy : policies) {
            String pkg = packages.get(policy.get("appKey"));
            if ("block".equals(policy.get("mode")) && pkg != null && !protectedPackages.contains(pkg)) wanted.add(pkg);
        }
        for (String pkg : new HashSet<>(owned)) {
            if (!wanted.contains(pkg)) {
                if (setSuspended(pkg, false)) {
                    owned.remove(pkg);
                    if (!save(owned)) { owned.add(pkg); releaseFailures.add(hash(pkg)); }
                }
                else releaseFailures.add(hash(pkg));
            }
        }
        for (Map<String, Object> policy : policies) {
            String pkg = packages.get(policy.get("appKey"));
            String mode = (String) policy.get("mode");
            String state;
            if (pkg == null) state = "not_installed";
            else if ("limit".equals(mode)) state = "unsupported";
            else if ("allow".equals(mode)) {
                Boolean suspended = isSuspended(pm, pkg);
                state = owned.contains(pkg) || suspended == null ? "failed" : (suspended ? "already_suspended" : "allowed");
            }
            else if (protectedPackages.contains(pkg)) state = "protected";
            else if (owned.contains(pkg)) {
                Boolean suspended = isSuspended(pm, pkg);
                state = suspended == null ? "failed" : (suspended || setSuspended(pkg, true) ? "blocked" : "failed");
            }
            else if (isSuspended(pm, pkg) == null) state = "failed";
            else if (Boolean.TRUE.equals(isSuspended(pm, pkg))) state = "already_suspended";
            else {
                // Persist intent first so consent withdrawal can recover even if the process dies.
                owned.add(pkg);
                if (!save(owned)) { owned.remove(pkg); state = "failed"; }
                else if (setSuspended(pkg, true)) state = "blocked";
                else { owned.remove(pkg); save(owned); state = "failed"; }
            }
            results.add(status(policy, state));
        }
        return response;
    }

    private boolean save(Set<String> packages) {
        return preferences.edit().putStringSet("suspended", new HashSet<>(packages)).commit();
    }

    private boolean setSuspended(String pkg, boolean suspended) {
        try {
            String[] failed = dpm.setPackagesSuspended(admin, new String[] {pkg}, suspended);
            Boolean actual = isSuspended(context.getPackageManager(), pkg);
            return failed.length == 0 && actual != null && actual == suspended;
        } catch (SecurityException | IllegalArgumentException e) { return false; }
    }

    private static Boolean isSuspended(PackageManager pm, String pkg) {
        try { return pm.isPackageSuspended(pkg); }
        catch (PackageManager.NameNotFoundException | SecurityException e) { return null; }
    }

    private Set<String> protectedPackages(PackageManager pm) {
        Set<String> protectedPackages = new HashSet<>();
        protectedPackages.add(context.getPackageName());
        protectedPackages.add("com.android.settings");
        Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
        for (ResolveInfo info : pm.queryIntentActivities(home, 0))
            if (info.activityInfo != null) protectedPackages.add(info.activityInfo.packageName);
        TelecomManager telecom = (TelecomManager) context.getSystemService(Context.TELECOM_SERVICE);
        if (telecom != null) {
            String dialer = telecom.getDefaultDialerPackage();
            if (dialer != null) protectedPackages.add(dialer);
        }
        return protectedPackages;
    }

    private static Map<String, Object> status(Map<String, Object> policy, String state) {
        Map<String, Object> row = new LinkedHashMap<>();
        row.put("appKey", policy.get("appKey"));
        row.put("mode", policy.get("mode"));
        row.put("status", state);
        return row;
    }

    private static String hash(String packageName) {
        try {
            byte[] bytes = MessageDigest.getInstance("SHA-256").digest(packageName.getBytes(StandardCharsets.UTF_8));
            StringBuilder result = new StringBuilder(64);
            for (byte value : bytes) result.append(String.format(java.util.Locale.ROOT, "%02x", value & 0xff));
            return result.toString();
        } catch (NoSuchAlgorithmException impossible) { throw new IllegalStateException(impossible); }
    }

    @Override public void close() { channel.setMethodCallHandler(null); }
}
