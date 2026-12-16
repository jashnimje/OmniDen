import '../../state/clock.dart' show nextRunTextFor;

/// "today 18:30", "tomorrow 06:30", "Mon 07:00" within a week, else
/// "3 Dec 07:00", or with [hour12] "today 6:30 PM". A card shows it as
/// "Next: today 18:30" in its summary line while it is on and a time, sun
/// or interval trigger has a next run.
String nextRunWords(DateTime at, {DateTime? now, bool hour12 = false}) =>
    nextRunTextFor(hour12, at, now: now);
