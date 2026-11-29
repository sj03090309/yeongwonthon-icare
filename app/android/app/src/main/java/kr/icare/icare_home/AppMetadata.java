package kr.icare.icare_home;

import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import java.util.Map;

/** Looks up metadata only for packages already observed in usage events. */
final class AppMetadata {
    static String category(int category) {
        switch (category) {
            case ApplicationInfo.CATEGORY_GAME: return "game";
            case ApplicationInfo.CATEGORY_AUDIO: return "audio";
            case ApplicationInfo.CATEGORY_VIDEO: return "video";
            case ApplicationInfo.CATEGORY_IMAGE: return "image";
            case ApplicationInfo.CATEGORY_SOCIAL: return "social";
            case ApplicationInfo.CATEGORY_NEWS: return "news";
            case ApplicationInfo.CATEGORY_MAPS: return "maps";
            case ApplicationInfo.CATEGORY_PRODUCTIVITY: return "productivity";
            case ApplicationInfo.CATEGORY_ACCESSIBILITY: return "accessibility";
            default: return "other";
        }
    }

    static void enrich(PackageManager manager, Map<String, Object> row) {
        Object id = row.get("appId");
        if (!(id instanceof String)) return;
        try {
            ApplicationInfo info = manager.getApplicationInfo((String) id, 0);
            row.put("category", category(info.category));
            row.put("categorySource", info.category == ApplicationInfo.CATEGORY_UNDEFINED ? "unavailable" : "android_os");
            CharSequence label = info.loadLabel(manager);
            if (label != null && !label.toString().equals(id)) {
                row.put("appName", label.toString());
            }
        } catch (PackageManager.NameNotFoundException | SecurityException ignored) {
            // Unavailable metadata remains an unknown category.
        }
    }
}
