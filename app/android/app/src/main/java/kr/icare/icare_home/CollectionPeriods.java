package kr.icare.icare_home;

import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZonedDateTime;
import java.time.temporal.ChronoUnit;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Builds non-overlapping local-day snapshots ending no later than the query time. */
final class CollectionPeriods {
    static final class Period {
        final Instant from;
        final Instant to;
        final Instant comparisonTo;
        final String comparisonUntil;

        Period(Instant from, Instant to, Instant comparisonTo, String comparisonUntil) {
            this.from = from;
            this.to = to;
            this.comparisonTo = comparisonTo;
            this.comparisonUntil = comparisonUntil;
        }
    }

    static List<Period> recentDays(Instant now, ZoneId zone) {
        LocalDate today = now.atZone(zone).toLocalDate();
        Instant midnight = today.atStartOfDay(zone).toInstant();
        LocalDate last = now.equals(midnight) ? today.minusDays(1) : today;
        List<Period> periods = new ArrayList<>();
        LocalTime cutoff = now.atZone(zone).toLocalTime().truncatedTo(ChronoUnit.MINUTES);
        for (int offset = 7; offset >= 0; offset--) {
            LocalDate date = last.minusDays(offset);
            Instant from = date.atStartOfDay(zone).toInstant();
            Instant next = date.plusDays(1).atStartOfDay(zone).toInstant();
            Instant to = next.isAfter(now) ? now : next;
            if (next.isAfter(now)) {
                Instant minute = now.truncatedTo(ChronoUnit.MINUTES);
                if (minute.isAfter(from)) to = minute;
            }
            ZonedDateTime localCutoff = date.atTime(cutoff).atZone(zone);
            Instant comparisonTo = localCutoff.toInstant();
            boolean validCutoff = localCutoff.toLocalDate().equals(date) && localCutoff.toLocalTime().equals(cutoff)
                    && comparisonTo.isAfter(from) && !comparisonTo.isAfter(to);
            if (from.isBefore(to)) periods.add(new Period(from, to, validCutoff ? comparisonTo : null,
                    validCutoff ? cutoff.toString() : null));
        }
        return Collections.unmodifiableList(periods);
    }

    private CollectionPeriods() {}
}
