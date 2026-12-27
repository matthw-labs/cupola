# ManualImport

The manual import wizard of one arr's connection (Radarr, Sonarr, Lidarr): three stations in one flow, Locate → Review → Track. A title's room, a queue row's ⋮ menu and Activity's `More` → `Manual import…` open it. Readarr has none.

Rendered from:

- `lib/features/import/presentation/manual_import_locate_screen.dart` (`ManualImportLocateScreen`);
- `lib/features/import/presentation/manual_import_review_screen.dart` (`ManualImportReviewScreen`) and `manual_import_review_rows.dart`;
- `lib/features/import/presentation/manual_import_progress_screen.dart` (`ManualImportProgressScreen`);
- `lib/features/import/presentation/manual_import_provider.dart` (`ManualImportFlowNotifier`, the flow's state).
- `lib/features/import/presentation/manual_import_edition_rows.dart` (`ManualImportEditionRows`, the album's edition lines) and `manual_import_edition_sheet.dart` (`ManualImportEditionSheet`, the edition picker).

The catalog test is `test/design_catalog/manual_import_catalog_test.dart`. The blocked downloads' Review, which Needs you opens, is its own card: `ImportReview`.

## Locate

- **The station bar**: `1 Locate · 2 Review · 3 Track`.
- **The jump points**, one rail: the download folders the queue writes to first (`Downloads` over the folder's last segment, at most two, none when the queue cannot be read), then the root folders (the name over `Library · <free> free`).
- **`Folder path`**: a field that goes to the folder typed, with `Go to this folder`.
- **The breadcrumb** opens at its end, so the folder being looked at is on screen however deep the path.
- **The folder's subfolders**, one row each (the name, the path, when it changed); a tap opens the folder and chooses it. With none: `No subfolders here` over `<n> files to scan in this folder.`, or `This folder is empty` over `Nothing to scan here.`
- **The foot**: `Scanning reads every file on the server. Large folders take minutes.`, then `Cancel` and the primary, `Scan "<folder>"` for the chosen folder.
- **Opening without a path**, the top of the server is listed to browse and nothing is chosen: the primary reads `Choose a folder`, disabled. `/` holds the system's folders, and scanning it would probe every file on the server. A path that came with the link (a queue row's download, a title's folder) is chosen as it opens.
- **A Review reached with no folder chosen** (an old link, a flow that started over) goes to Locate instead of scanning anything.

## Review

- The folder scanned, `Choose another folder`, the filters (`3 ready`, `1 needs a match`, `2 other`).
- **Matched files**, grouped by title, each file with its checkbox, its identity and `Ready`. A sample reads `Sample`: the scan does not tick it, and neither do `Select all ready files` (the icon button in the bar) nor a title's own checkbox. It is ticked by hand, on its row.
- **A flow opened from a title** (`Manage › Import a file`, a series or artist page) names it on every station: `Radarr · for The Lion King · 2 files`. A file the service matched to another title arrives unticked, under a blue note: `1 file is for another title, so we left it unticked.`, or, when no file is for the title, `Radarr matched none of these files to The Lion King. A file you tick goes to the title on its row.` (`Manual import` scenes: the mixed folder and the one-file folder.)
- **Needs you**: the files without an identity (`No match`, `Needs match`), each opening the match sheet.
- **Already in the library**: a file the service already holds reads `Imported`, is never ticked, and can be sent again by hand. Lidarr marks it when its own track points at that file.
- **Other files**: what the arr does not import, hidden by default.
- **The foot**, drawn only once the scan has answered: the mode (`Auto`, `Move`, `Copy`), the selection line `N selected · re-imports · identities · size` (no denominator: the header above carries `N of M selected`; an empty selection reads `Nothing selected`), and `Import N files` in the service's ink, with a confirmation `Import N files into <Service>?`.
- **An import never answered** may have started: the app looks for it among the service's own commands, and with none there says `Radarr did not answer in time, so we cannot say whether the import started. Look in Radarr → System → Tasks, then import again if it is not there.` The files stay ticked.
- **A Lidarr row** titles the matched track (`Papercut`, `Track A + B`), and its meta line leads with the album: `From Zero · FLAC · Original · 2.5 MB`. The track code reads `Track 1`, or `Disc 2 · Track 1` when the album's scanned files span more than one disc. Files sort by disc, then track.
- **A Readarr row** titles the matched book and its meta line leads with its author. The flow opened from an author names her on every station (`Readarr · for Jane Austen`), and the match sheet asks `Which author?`, then `Which book?`; the edition is the book's `foreignEditionId`, sent with the import, never chosen. When the book list cannot be read, the sheet goes back to `Which author?` with the refusal said over the list: no wait is left running, and picking an author again retries the read.
- **The scan's wait**: `Reading the files in <folder>…`, the clock from three seconds, the explanation from ten (`<Service> checks every file before it answers. A large folder can take a few minutes.`), and `Cancel`, which stops the request and returns to Locate on the same folder with no error. The Review of a blocked download waits in the same widget.

## Edition (Lidarr)

An album's release (edition) is a choice Lidarr makes for the files, and the Review lets the user change it when Lidarr refused them:

- **The offer**, under the refused files of the album, in `Needs you` or its matched group: the reason the arr gave, one line on what it compared them with (`Lidarr compared them with Meteora, 13 tracks. The download has 89 files: another edition of the album may fit.`), and `Choose the edition`. Offered only when the album has more than one release, the compared release is listed, and the download holds more files than that release has tracks. Nowhere else.
- **The sheet** `Which edition is this?`: one radio row per release, its title with the disambiguation in brackets, and a second line of format, tracks, country and label, with what Lidarr did not send left out. `Compared now` marks the release it compared with, and `89 tracks, like the download` marks the one with as many tracks as the download has files. The sheet starts on that one when exactly one has them, else on the compared one. `Check against this edition` checks the files; choosing alone imports nothing.
- **The wait** while Lidarr checks them: `Checking 89 files against the 20th Anniversary Edition…`, the clock, the note `Lidarr checks every file before it answers. A large download can take a few minutes.`, and `Cancel`, which keeps the files as they were.
- **The result**: `All 89 files match the 20th Anniversary Edition.` or `86 files match the 20th Anniversary Edition. Lidarr still refuses 3.`, above the album's edition line (`20th Anniversary Edition · 5 CD · 89 of 89 selected`) with `Change`. A refused file keeps Lidarr's reason under `Choose another edition`. A failure says why and offers `Retry`.

## Track

The command as the arr runs it: `Queued`, `Running`, `Completed`, `Failed`; `Started`, `Duration`, `Files`; `Per-file results appear in Activity → History.` once done; `Back to review` and `Retry` when it failed, `Done` otherwise.
