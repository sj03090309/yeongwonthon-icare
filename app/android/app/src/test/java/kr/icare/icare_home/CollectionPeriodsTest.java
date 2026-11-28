package kr.icare.icare_home;

import org.junit.Test;
import java.time.Instant;
import java.time.ZoneId;
import java.util.List;
import static org.junit.Assert.*;

public class CollectionPeriodsTest {
    @Test public void coversEightLocalDatesWithCurrentDayEndingAtNow() {
        Instant now = Instant.parse("2026-11-29T04:20:00Z");
        List<CollectionPeriods.Period> periods = CollectionPeriods.recentDays(now, ZoneId.of("Asia/Seoul"));
        assertEquals(8, periods.size());
        assertEquals(Instant.parse("2026-11-21T15:00:00Z"), periods.get(0).from);
        assertEquals(Instant.parse("2026-11-28T15:00:00Z"), periods.get(7).from);
        assertEquals(now, periods.get(7).to);
        assertEquals("13:20", periods.get(0).comparisonUntil);
        assertEquals(Instant.parse("2026-11-22T04:20:00Z"), periods.get(0).comparisonTo);
        for (int i = 1; i < periods.size(); i++) assertEquals(periods.get(i - 1).to, periods.get(i).from);
    }

    @Test public void daysFollowLocalBoundariesDuringDaylightSavingChanges() {
        List<CollectionPeriods.Period> periods = CollectionPeriods.recentDays(
                Instant.parse("2026-11-02T18:00:00Z"), ZoneId.of("America/New_York"));
        CollectionPeriods.Period transition = periods.stream().filter(p -> p.from.equals(Instant.parse("2026-11-01T04:00:00Z"))).findFirst().orElseThrow();
        assertEquals(Instant.parse("2026-11-02T05:00:00Z"), transition.to);
        assertEquals(25, java.time.Duration.between(transition.from, transition.to).toHours());
    }

    @Test public void midnightDoesNotProduceEmptyCurrentDay() {
        List<CollectionPeriods.Period> periods = CollectionPeriods.recentDays(
                Instant.parse("2026-11-29T00:00:00Z"), ZoneId.of("UTC"));
        assertEquals(8, periods.size());
        assertEquals(Instant.parse("2026-11-29T00:00:00Z"), periods.get(7).to);
        for (CollectionPeriods.Period period : periods) assertTrue(period.from.isBefore(period.to));
    }
}
