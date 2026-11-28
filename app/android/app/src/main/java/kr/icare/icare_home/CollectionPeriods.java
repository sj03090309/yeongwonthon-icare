package kr.icare.icare_home;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Builds non-overlapping local-day snapshots ending no later than the query time. */
final class CollectionPeriods {
    static final class Period {
        final Instant from;
        final Instant to;

        Period(Instant from, Instant to) {
            this.from = from;
            this.to = to;
        }
    }

    static List<Period> recentDays(Instant now, ZoneId zone) {
        LocalDate today = now.atZone(zone).toLocalDate();
        Instant midnight = today.atStartOfDay(zone).toInstant();
        LocalDate last = now.equals(midnight) ? today.minusDays(1) : today;
        List<Period> periods = new ArrayList<>();
        for (int offset = 6; offset >= 0; offset--) {
            LocalDate date = last.minusDays(offset);
            Instant from = date.atStartOfDay(zone).toInstant();
            Instant next = date.plusDays(1).atStartOfDay(zone).toInstant();
            Instant to = next.isAfter(now) ? now : next;
            if (from.isBefore(to)) periods.add(new Period(from, to));
        }
        return Collections.unmodifiableList(periods);
    }

    private CollectionPeriods() {}
}
