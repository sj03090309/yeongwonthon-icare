package kr.icare.icare_home;

import org.junit.Test;

import java.time.Instant;
import java.time.ZoneId;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

import static org.junit.Assert.*;

public class UsageIntervalsTest {
    private static long t(String text) { return Instant.parse(text).toEpochMilli(); }

    @Test public void splitsAtLocalMidnightAndDoesNotDoubleCountOverlappingActivities() {
        long start = t("2026-11-28T23:50:00Z");
        long end = t("2026-11-29T00:10:00Z");
        List<UsageIntervals.Event> events = Arrays.asList(
            new UsageIntervals.Event(start, "app.game", "A", true),
            new UsageIntervals.Event(start, "app.game", "A", true),
            new UsageIntervals.Event(start + 300000, "app.game", "B", true),
            new UsageIntervals.Event(start + 900000, "app.game", "A", false),
            new UsageIntervals.Event(end, "app.game", "B", false)
        );
        UsageIntervals.Result result = UsageIntervals.aggregate(events, start, end + 1, ZoneId.of("UTC"));
        assertEquals("HISTORY_UNVERIFIED", result.missingIntervals.get(0).get("reason"));
        assertEquals(2, result.rows.size());
        assertEquals("2026-11-28", result.rows.get(0).get("localDate"));
        assertEquals(600000L, result.rows.get(0).get("durationMs"));
        assertEquals("2026-11-29", result.rows.get(1).get("localDate"));
        assertEquals(600000L, result.rows.get(1).get("durationMs"));
        assertEquals(600000L, ((Map<?, ?>) result.rows.get(0).get("timeBands")).get("night"));
    }

    @Test public void unmatchedBoundaryIsReportedInsteadOfInventingUsage() {
        long start = t("2026-11-28T00:00:00Z");
        long end = start + 3600000;
        UsageIntervals.Result result = UsageIntervals.aggregate(Arrays.asList(
            new UsageIntervals.Event(start + 1000, "private.app", "A", false),
            new UsageIntervals.Event(start + 2000, "private.app", "A", true)
        ), start, end, ZoneId.of("UTC"));
        assertTrue(result.rows.isEmpty());
        assertTrue(result.missingIntervals.stream().anyMatch(interval -> "INCOMPLETE_EVENTS".equals(interval.get("reason"))));
    }

    @Test public void deviceShutdownDoesNotConnectSessionsAcrossRestart() {
        long start = t("2026-11-28T00:00:00Z");
        UsageIntervals.Result result = UsageIntervals.aggregate(Arrays.asList(
            new UsageIntervals.Event(start + 1000, "app.game", "A", true),
            UsageIntervals.Event.reset(start + 2000),
            new UsageIntervals.Event(start + 3000, "app.game", "A", true),
            new UsageIntervals.Event(start + 4000, "app.game", "A", false)
        ), start, start + 5000, ZoneId.of("UTC"));
        assertEquals(1000L, result.rows.get(0).get("durationMs"));
        assertTrue(result.missingIntervals.stream().anyMatch(interval -> "INCOMPLETE_EVENTS".equals(interval.get("reason"))));
    }
    @Test public void emptyHistoryDoesNotClaimCompleteObservation() {
        long start = t("2026-11-28T00:00:00Z");
        long end = start + 3600000;
        UsageIntervals.Result result = UsageIntervals.aggregate(Arrays.asList(), start, end, ZoneId.of("UTC"));
        assertEquals(1, result.missingIntervals.size());
        assertEquals("HISTORY_UNVERIFIED", result.missingIntervals.get(0).get("reason"));
    }
}
