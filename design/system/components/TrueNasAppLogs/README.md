# TrueNasAppLogs

The Logs page of one container of an installed TrueNAS app: the last 200 lines, then each new line as the container writes it. Pushed from the app page's Containers card, where each row with an id opens it.

Rendered from `lib/features/truenas/presentation/apps/truenas_app_logs_screen.dart`, over the section chrome of `lib/features/truenas/presentation/widgets/truenas_section_scaffold.dart`, by `test/design_catalog/true_nas_app_logs_catalog_test.dart` (the `TrueNasAppLogs` card). The stream is `app.container_log_follow` (`lib/features/truenas/presentation/apps/truenas_apps_providers.dart`, `truenasContainerLogProvider`); its frames parse in `lib/features/truenas/domain/models/app_live.dart`. The clock is `formatClockTimeWithSeconds` in `lib/core/utils/date_format.dart`.

## Order

1. **Title** `Logs`, and under it the summary: the container's name, then `last 200 lines`, joined by the dot (`jellyfin · last 200 lines`). Without the app loaded, the summary is `last 200 lines` alone.
2. **Follow new lines**: one switch row in a card, on by default.
3. **A failure**, when the stream fails: the usual inline error with its Retry, above the lines. The lines already read stay.
4. **Lines**, oldest first, newest last, in the mono data voice at the small size. Each line is its time on the phone's clock with seconds (`21:41:07`, or `9:41:07 PM` on a 12-hour phone), then its text. A line with no time reads `—`.
5. **The ended line**, `The log ended here.`, dim, under the last line, when the server ends the stream cleanly (the container stopped, or the follow finished).

Before any line, the list reads `No lines yet.` in the dim voice.

## Tone

A line whose text holds a warning or error level as a whole token (`[WRN]`, `WARN`, `WARNING`, `[ERR]`, `ERROR`, `[FTL]`, `FATAL`, any case) is amber, the fault tone, from `statusToneColor(…, StatusTone.warning)`. Every other line is in the quiet ink. A word inside another word (`errors`, `warned`, `FATALITY`) does not count.

## Following

Follow is on at first: the list keeps its newest line in view as lines arrive. A drag up the list turns it off, so an older line can be read without being pulled back down. Turning the switch on again jumps to the newest line. The list holds at most 1000 lines; the oldest go first.

## States in the catalog

- Following: twelve lines with a warning, an error and a fatal among ordinary lines, the newest in view under Follow new lines on.
- Ended: five lines, then `The log ended here.`
- Text at 200%: the switch and six lines at twice the reading size; a long line wraps under its time.

## Do / don't

- Do keep the time and the text in one line of text, so a screen reader reads a line as one sentence.
- Do show a failed stream as the retry, never as an empty log.
- Don't trim the lines in view to make room for a warning: the amber is the mark, not a filter.
- Don't show `The log ended here.` for a failure. A failure is the retry, and a stream that merely went quiet is not an end.
- Don't reach for a clock with no seconds here: the seconds are how two lines in the same minute are told apart.
