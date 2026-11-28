package kr.icare.icare_home;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Converts complete activity lifecycles to estimated local-day usage. */
final class UsageIntervals {
    static final class Event {
        final long timestamp;
        final String appId;
        final String activity;
        final boolean resumed;
        final boolean reset;

        Event(long timestamp, String appId, String activity, boolean resumed) {
            this.timestamp = timestamp;
            this.appId = appId;
            this.activity = activity;
            this.resumed = resumed;
            this.reset = false;
        }

        private Event(long timestamp) {
            this.timestamp = timestamp;
            this.appId = null;
            this.activity = null;
            this.resumed = false;
            this.reset = true;
        }

        static Event reset(long timestamp) { return new Event(timestamp); }
    }

    static final class Result {
        final List<Map<String, Object>> rows = new ArrayList<>();
        final List<Map<String, Object>> missingIntervals = new ArrayList<>();
    }

    private static final class Active {
        final Set<String> activities = new HashSet<>();
        long started;
    }

    private static final class Daily {
        final String date;
        final String appId;
        long duration;
        long night;
        int sessions;
        final Map<String, Long> bands = new LinkedHashMap<>();

        Daily(String date, String appId) {
            this.date = date;
            this.appId = appId;
        }

        Map<String, Object> asMap() {
            Map<String, Object> row = new LinkedHashMap<>();
            row.put("localDate", date);
            row.put("appId", appId);
            row.put("category", "other");
            row.put("durationMs", duration);
            row.put("sessionCount", sessions);
            row.put("nightDurationMs", night);
            row.put("timeBands", bands);
            return row;
        }
    }

    static Result aggregate(List<Event> input, long from, long to, ZoneId zone) {
        if (from >= to) throw new IllegalArgumentException("invalid range");
        Result result = new Result();
        // Android does not expose the retained event history boundary.
        Map<String, Object> unverified = new LinkedHashMap<>();
        unverified.put("fromUtcMs", from);
        unverified.put("toUtcMs", to);
        unverified.put("reason", "HISTORY_UNVERIFIED");
        result.missingIntervals.add(unverified);
        List<Event> events = new ArrayList<>(input);
        events.sort(Comparator.comparingLong(event -> event.timestamp));
        Map<String, Active> active = new HashMap<>();
        Map<String, Daily> days = new HashMap<>();
        Set<String> seen = new HashSet<>();
        for (Event event : events) {
            if (event.timestamp < from || event.timestamp >= to) continue;
            if (event.reset) {
                for (Active state : active.values()) {
                    if (!state.activities.isEmpty()) missing(result, state.started, event.timestamp);
                }
                active.clear();
                continue;
            }
            if (event.appId == null || event.appId.isEmpty()) continue;
            String activity = event.activity == null ? "" : event.activity;
            String identity = event.timestamp + "\u0000" + event.appId + "\u0000" + activity + "\u0000" + event.resumed;
            if (!seen.add(identity)) continue;
            Active state = active.computeIfAbsent(event.appId, ignored -> new Active());
            if (event.resumed) {
                if (state.activities.isEmpty()) state.started = event.timestamp;
                state.activities.add(activity);
            } else if (!state.activities.remove(activity)) {
                missing(result, from, event.timestamp);
            } else if (state.activities.isEmpty()) {
                addInterval(days, event.appId, state.started, event.timestamp, zone);
            }
        }
        for (Active state : active.values()) {
            if (!state.activities.isEmpty()) missing(result, state.started, to);
        }
        List<String> keys = new ArrayList<>(days.keySet());
        keys.sort(String::compareTo);
        for (String key : keys) result.rows.add(days.get(key).asMap());
        return result;
    }

    private static void missing(Result result, long from, long to) {
        if (from >= to) return;
        Map<String, Object> interval = new LinkedHashMap<>();
        interval.put("fromUtcMs", from);
        interval.put("toUtcMs", to);
        interval.put("reason", "INCOMPLETE_EVENTS");
        result.missingIntervals.add(interval);
    }

    private static void addInterval(Map<String, Daily> days, String appId, long start, long end, ZoneId zone) {
        Set<String> countedDays = new HashSet<>();
        while (start < end) {
            ZonedDateTime local = Instant.ofEpochMilli(start).atZone(zone);
            LocalDate date = local.toLocalDate();
            int hour = local.getHour();
            String band = hour < 6 || hour >= 22 ? "night" : hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening";
            long next = date.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli();
            for (int boundary : new int[]{6, 12, 18, 22}) {
                long candidate = date.atTime(boundary, 0).atZone(zone).toInstant().toEpochMilli();
                if (candidate > start && candidate < next) next = candidate;
            }
            long stop = Math.min(end, next);
            if (stop <= start) throw new IllegalStateException("invalid local time boundary");
            String dateText = date.toString();
            String key = dateText + "\u0000" + appId;
            Daily daily = days.computeIfAbsent(key, ignored -> new Daily(dateText, appId));
            long elapsed = stop - start;
            daily.duration += elapsed;
            daily.bands.put(band, daily.bands.getOrDefault(band, 0L) + elapsed);
            if (band.equals("night")) daily.night += elapsed;
            if (countedDays.add(dateText)) daily.sessions++;
            start = stop;
        }
    }
}
