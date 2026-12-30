# Changelog

## 1.5.1-beta

Five corrections: an action reaches what the screen describes, and Cupola says how
something ended only when it knows. This update installs over 1.5.0-beta and keeps your
connections.

### Fixed

- **A Proxmox backup keeps its own name.** Proxmox gives the number of a deleted machine
  to the next one, and Cupola called an old backup by the name of the machine that has its
  number now. It goes by the first line of the backup's notes, or by its number when there
  are none, and restoring it over a machine its notes do not name says so first.
- **A movie with two downloads** acts on the right one. The panel on its page could
  describe the stuck download and open the healthy one. It now opens the one it describes,
  and the other keeps a row of its own.
- **A command in a Proxmox machine that gets no answer** is no longer said not to have
  run. Cupola says that it may have run, or that it started, and offers *Retry* only when
  it certainly did not. The same goes for a virtual machine's QEMU monitor.
- **Nginx Proxy Manager's advanced configuration** says what nginx did after reading the
  host again. When nginx refused what you saved, the page said that it had reloaded all the
  same.
- **The calendar of someone from the household** shows their own requests even when Cupola
  had not saved who they are in Seerr. It could show everybody's, or none. It asks Seerr
  now, and says so when Seerr does not answer.

### Known limits

- **The corrections for Proxmox commands and Nginx Proxy Manager** have been tried in
  our tests, not yet against a real server.
- **Proxmox VE** has been tried on one real 9.3 node, not on a cluster of several, on Ceph
  or on version 8. The SPICE viewer is left out, and what Proxmox keeps for root is shown
  with the command to run.
- **Before Proxmox VE 9.1**, *Take it out of the rules too*, asked when a guest leaves high
  availability, is shown and has no effect.
- **A container's log** shows its newest lines and does not follow on by itself.
- **Komodo 1** has not been tried.
- **Magnet links and files** open Cupola on Android, iPhone, iPad and Mac, not on Windows
  or Linux.
- **New TrueNAS virtual machines** are made in TrueNAS from 25.04.2 on. Cupola runs the
  ones you have.
- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.
- **Authors find in your library only**: Readarr no longer offers a lookup to ask.
- **A paused Unraid container offers no action**, because the Unraid API we
  support has no way to resume one.
- **The Android code scanner** has been tried on an emulator, not yet on a phone.

## 1.5.0-beta

Proxmox VE, Deluge and four more container managers join, twenty-five services in all,
and magnet links, `.torrent` and `.nzb` files open in Cupola. This update installs over
1.4.0-beta and keeps your connections.

### Added

- **Proxmox VE.** Everything its web interface does, for one node or a whole cluster:
  create, start, back up, move and delete virtual machines and containers, change their
  hardware, take a snapshot and go back to it, open a VM's screen, a container's console
  or a node's shell. Behind them the storages, the backup jobs, the networks, the
  firewall, high availability, Ceph, the users and what they may do. A backup that failed
  is in *Needs you*, a replication opens its log, and its disks are in the Home's
  Storage.
- **Proxmox starts by looking.** A new connection changes nothing until you say how far
  Cupola may go, on that connection and that device: the everyday commands, or full
  control. It signs in with an API token, never a password, only over https://, and gives
  you the commands that make a token holding just what the level needs.
- **Deluge, the twentieth service.** Add a Deluge 2 with the address of its Web UI and
  its password and it gets four tabs, as Transmission has: Overview, Queue, Labels and
  Session. A torrent opens with its Files and Trackers, a file takes its own priority,
  and from the queue you can stop, resume, verify, move to the top, cap the speeds, look
  for peers again or remove several at once. Its downloads join the others on Home and in
  Activity, a stuck one says why in *Needs you*, and if Deluge's Label plugin is off you
  can turn it on from the Labels tab.
- **Portainer, Dockhand, Komodo and Arcane.** If one of them runs your containers instead
  of Dockge, Cupola now speaks to it. All four share one set of screens: every stack and
  container on a board, with what crashed, is unhealthy or keeps restarting on top, and
  you can start, stop, restart and update a stack, or start, stop and restart a container
  and read its log.
- **Magnet links, .torrent and .nzb files open in Cupola.** Tap a magnet link in the
  browser, or open a file, and the add form of your download client comes up filled in,
  over the page you were on. With more than one client we ask which. Nothing is added
  until you say so. On Android, iPhone, iPad and Mac.
- **Your TrueNAS virtual machines, all of them.** The VMs you make in TrueNAS 25.04.2 and
  later were missing from Cupola, which only read the older Incus ones. Both are in one
  list now: start, stop and restart them, and open one for its CPUs, memory, disks and
  autostart. If a VM ignores a stop, we say it is still running.
- **TrueNAS 27.** Its containers are listed, started, stopped, restarted and deleted from
  Cupola, and your key's permissions are read by that release's rules.
- **Bookshelf connects through the Readarr entry.** Use its address and API key there, and
  author pages no longer call it retired.

### Changed

- **The Stack counts what needs you.** Its header could read *19 of 19 answering* over
  rows that named five services in trouble. Header and rows follow one count now, and
  services in the same state share one line.
- **A service's Overview keeps its figures in view.** The tiles under the header share the
  width of the screen instead of running past its edge, and *Needs you* counts in words:
  `1 fault`, `18 faults`.
- **A TrueNAS pool with errors on a disk reads *Has errors***, where it said *Healthy* beside
  the disk's own errors.
- **A title's page** gives its overview and credits an *About* heading, leaves out a rating
  that has nothing for the title, and says *Added without a request* for what Seerr found
  by itself.
- **One family of icons and one shape of corner** on every screen and every system.

### Fixed

- **Android 17 reaches your servers.** Android 17 keeps apps off the local network until
  you allow it, and Cupola never asked: every service read *Nothing answered at this
  address*. It now asks before the first connection, or as it opens if you were already set
  up (Android calls it *Nearby devices*). If the answer is no, on any system that has this
  permission, the Home says so and takes you to where you can change it.
- **A widget opens its page on Android.** With Cupola already open, tapping one brought
  the app forward on the page you had left, and nothing more.
- **Setting up on a small phone.** With no API key typed, *Test connection* seemed to do
  nothing: the answer was hidden under the buttons. It now asks for the key at its field,
  and the first page no longer cuts its sentence short.
- **Larger text on Android** no longer loses the last line under a picture. From the
  second step up of the phone's font size, the year under a poster and the part an actor
  plays were cut. At the largest sizes a page's title, a person's address and the lines
  that explain a setting are whole too.
- **TalkBack says what a thing is before how it is.** A list read *1957, Missing, 12 Angry
  Men*; it reads *12 Angry Men, 1957, Missing* now. On both systems a dot, a dash or a
  percent sign is said in words or as a pause, nothing is read twice, *Coming up* tells
  you of its way to the calendar, and after you answer a request you go on from there
  instead of from the top of the page.
- **NZBGet takes your .nzb files.** A file added from the phone reached it unreadable, and
  an indexer's API link was queued under a name NZBGet ignores. Both are added now.
- **Downloads no title claims** are in Radarr's, Lidarr's and Readarr's queue, as they
  were in Sonarr's. When the service cannot tell which of your titles a finished download
  is for, two movies of the same name for instance, it waits for you, and Cupola did not
  show it. The service's Overview now counts the same ones as the Home.
- **Sonarr's Wanted opens a long backlog.** Twenty thousand missing episodes took twenty
  seconds and stopped at 12,500; now they are all there in a few. Two series of the same
  name are two rows.
- **Missing is the number Radarr and Sonarr give.** The figure over the library also
  counted movies with no year yet and the episodes of series you do not monitor. It is
  the number of their own Wanted now.
- **Finding a title in Japanese, Chinese or Thai** works from any part of it. Those
  scripts put no space between words, and only the start of the title was found.
- **Plex libraries on different metadata agents** are all asked. With the series on Plex's
  own and the anime on another, a title's page read *Not on Plex* for what was in the
  second.
- **A name of your own domain that leads home takes http://** (#22). With
  `http://radarr.example.com` answered by your own DNS with an address in the house, the
  address was refused as if it crossed the internet. Cupola asks where the name leads now,
  and takes it when that is your network. Away from home, where the same name can lead
  outside, it is not used, and your key is not sent.
- **Play is back on Jellyfin titles** (#24). Cupola asked Jellyfin for a title by its TMDB,
  TVDB or IMDb number, which Jellyfin does not search by, so only the first few titles of a
  library got their *Play* from Radarr, Sonarr and Seerr pages. Every title your Jellyfin
  has is found now, by its name and year when it has no number there, and one it does not
  have reads *Not on Jellyfin*. Thanks to Asher Levi, whose pull request (#25) showed us
  the movies that sit in a collection.
- **A title in two libraries of one media server** counts both. With the movies in HD and
  in 4K on Plex, Jellyfin or Emby, its row read whichever the server listed first: it says
  `1080p and 2160p` now, and *Play* opens the better copy, or the one you are partway in. A
  series split between two libraries lists the episodes of both.
- **Adding a title where nothing can be searched** says so. On a Radarr or a Sonarr with no
  indexer to search, Cupola promised to ask "your 0 indexers". *Search when added* is off
  there now, and the title is only added.
- **A command Transmission, SABnzbd or NZBGet turns down** is no longer said to have maybe
  gone through, when the service had already answered no. Thanks to SlimGary, whose pull
  request (#26) pointed it out.
- **Try another download** works when the download client will not remove the old one, as
  behind a relay that forbids it. The whole request failed there. Now the release is
  blocklisted, another is looked for, and Cupola says that the old download is still in the
  client. It also starts the search itself on a Radarr, Sonarr, Lidarr or Readarr with
  *Redownload Failed* off, where it promised one that never came. Thanks to Cole Axelson,
  whose pull request (#18) found both.
- **A connection with an address for home** goes back to it sooner. If the phone was busy
  as Cupola opened, the connection could stay on its address for away until the next check,
  five minutes later. Home gets a second try after a few seconds.
- **qBittorrent 5.2 and later** say a wrong password the way they refuse an address, and
  Cupola blamed the address. It now tells the two apart and names the password.
- **Dockge with agents** lists only the stacks of the instance you are looking at. The
  lists of the others came in over it, and a stop could reach the stack of the same name
  on another host.
- Pulling Activity to refresh no longer cancels the release searches running in the
  background, nor drops the results waiting for you.
- The number on Activity counts new requests, reported problems, failing indexers and
  rule violations as they come, not only after a pull.
- **TrueNAS.** An update installed on one server can no longer offer its restart on
  another. Editing a dataset sends only what you changed, so its compression keeps
  following the parent's, and a comment can be emptied. Deleting an app says what goes
  with it, its Docker volumes, and what stays, the folders on your pools.
- **Deleting a TrueNAS dataset that has snapshots works.** It used to fail after the
  server had already removed the shares and tasks on it. Now one question names what goes,
  the snapshots, the datasets under it, the shares and tasks, and which apps and VMs stop.
  A pool's own dataset no longer offers it.
- The calendar shows the episodes of its last day, and those of the first hours of today.
- A 4K request for a series offers the seasons missing in 4K, not the ones missing in HD.
- **Importing by hand.** A match you corrected stays after you look at the progress, a new
  scan no longer offers files already on their way, a new quality keeps the Lidarr edition
  you chose, and a library that does not answer says so instead of loading for ever. When
  the service does not answer your import, we look for it there before offering it again,
  and with none there we say where you can check.
- A long form opens all the way when the keyboard comes up. Pulled down while you typed, it
  could shrink until nothing of it was left on screen.
- With *Hide what I have* on, a long list reads on until it finds something you do not
  have.
- A link can no longer put an address of its own beside the saved key of a connection, and
  an invite asks before it adds an address to the Seerr you have.
- A small speed limit on a Transmission torrent is kept, not taken off.
- **Older servers are read in full.** Wanted works on Radarr 4, which has no list of it, a
  series can be added to Sonarr 3, and its imports reach the Home. An Unraid whose API is
  from before 4.16 shows its array, its containers and its disks again.
- **A connection test offers the way out.** When the address you typed answers in plain
  http and is on your own network, *Use http* corrects it and tests again. A Seerr that
  nobody finished setting up says so and opens, instead of blaming your key.
- Adding a movie or a series to a Radarr or a Sonarr with no folder yet says what is missing
  and opens the page that adds it.
- The Overviews of Radarr, Sonarr, Lidarr and Readarr put a failing health check in
  *Needs you*, as the Home does, and open the page where it is fixed.
- Nginx Proxy Manager no longer reads as off right after a change to one of its hosts.
- Libraries and the Home scroll with less work, and posters stay on the device for
  libraries of more than a few hundred titles.
- A complete series waiting for a manual import no longer fills half the Home with every
  run of episodes: *Needs you* says how many episodes and in which seasons.
- A season pack that is stuck reads as a sentence in *Needs you* and its notification,
  `Slow Horses S4 E1–E6 is stuck`.

### Known limits

- **Proxmox VE** has been tried on one real 9.3 node, not on a cluster of several, on Ceph
  or on version 8. The SPICE viewer is left out, and what Proxmox keeps for root is shown
  with the command to run.
- **Before Proxmox VE 9.1**, *Take it out of the rules too*, asked when a guest leaves high
  availability, is shown and has no effect.
- **A container's log** shows its newest lines and does not follow on by itself.
- **Komodo 1** has not been tried.
- **Magnet links and files** open Cupola on Android, iPhone, iPad and Mac, not on Windows
  or Linux.
- **New TrueNAS virtual machines** are made in TrueNAS from 25.04.2 on. Cupola runs the
  ones you have.
- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.
- **Authors find in your library only**: Readarr no longer offers a lookup to ask.
- **A paused Unraid container offers no action**, because the Unraid API we
  support has no way to resume one.
- **The Android code scanner** has been tried on an emulator, not yet on a phone.

## 1.4.0-beta

TrueNAS becomes a console you can change things from, Unraid and the media servers
catch up with it, and services of one kind now offer the same things the same way.
This update installs over 1.3.0-beta and keeps your connections.

### Added

- **TrueNAS settings you can change.** General, Network (name, gateway and name
  servers), Advanced and Email share one form that counts your changes and asks
  before it applies them. A network interface can be tried for 60 seconds before
  you keep it, and the Update page installs the update TrueNAS has available, with
  its release notes and what stops while it runs. Each control follows what your
  API key may do.
- **TrueNAS storage, apps and protection in more depth.** Storage has a Disks view
  and a page for each disk, with a running scrub and what ZFS counted apart from
  what the disk reported. A dataset says what uses it. An app shows its
  containers, ports, folders, live figures and its container log, and what an
  upgrade would change. Data protection leads with what each task last did.
- **Unraid grows a Storage tab and a System tab.** A disk, a container and a share
  each open their own page. Containers start and stop from their rows, and the
  Array tab runs the parity check with Start, Pause, Resume and Cancel.
- **The three media servers share one bar.** Plex, Jellyfin and Emby get the same
  six tabs: Activity holds what is playing now and the history, Libraries holds
  the playlists, and a playlist opens its entries in their own order. Plex gets
  Users and Tasks, Jellyfin and Emby get the server's activity log, and Stop asks
  the same way everywhere.
- **Download clients offer the same things.** SABnzbd gets a Feeds tab, adding by
  file and a selection bar. NZBGet adds with a category or a file from disk and
  gets a selection bar too. Transmission adds from the bar, opens a torrent with its
  Files and Trackers, caps one torrent's speeds and looks for peers again on a
  stuck download. qBittorrent gets a Session tab with its limits, queueing and
  connections. All four say what needs you even at rest.
- **Readarr joins the others.** Manual import works for books, and Queue, Wanted
  (missing and cutoff unmet) and History draw books as the other arrs draw theirs.
  Overview shows what was recently added.
- **Lidarr can check a download against another edition** when it refused every
  file because it compared them with an edition that has fewer tracks.
- **What's new after an update.** Home shows the release's notes once, and About
  keeps them. About also opens the privacy page.

### Changed

- **Lidarr and Readarr open on Coming up**, over the same seven days as Radarr and
  Sonarr, and all four arrs end on one Root folders section.
- **TrueNAS says each state in one word**: Running, Stopped, Off, Succeeded, In
  progress, never the API's capitals. Stopping or upgrading asks first.
- **Wide windows use the room.** An Overview takes two columns from 960, and a
  list tab keeps its rows in a readable column. On an iPad the tab bar stays a
  large phone's width.
- **Dates and times follow your phone's date order and 12 or 24 hour clock.**
- **Needs you holds faults and approvals only.** A missing or below-cutoff title
  sits under Wanted.
- **Away from home, only a connection whose one address is local is held back**
  (#20). A Tailscale or public address is asked wherever you are.
- **Reduce Motion is respected everywhere**, and icons are sized by the text beside
  them.

### Fixed

- **Plex Users no longer lists 22 blank rows** a real Plex server adds for its
  system accounts.
- **Manual import names the title it came from** and lets the wait go. A file
  matched to another title is no longer ticked, and a Lidarr file already in the
  library is no longer offered as new.
- **A pull, a return or a lost reply no longer leaves a page stale.** A write that
  may have landed is read back before it is offered again.
- **TrueNAS reads big servers and 25.10.** Datasets and snapshots no longer time
  out, the Update row works on 25.10, and a disk reads amber only at its own
  temperature limit.
- **A download client's selection stays with its connection.** Switching
  connections no longer carries picked rows to the other one.
- **SABnzbd bulk actions say how many were done** when only some were, and adding
  by file says so when SABnzbd names no job.
- **The scrub of a TrueNAS pool reads as stopped when it is paused**, and its
  refresh no longer throws away its own read.
- **Seerr readbacks follow the account in use**, including for a connection made
  with an API key, and a requester sees why a control is dimmed.
- **The floating tab bar follows your finger when you grab it mid-spring.**

### Known limits

- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.
- **Authors find in your library only**: Readarr no longer offers a lookup to ask.
- **A paused Unraid container offers no action**, because the Unraid API we
  support has no way to resume one.
- **The Android code scanner** has been tried on an emulator, not yet on a phone.

## 1.3.0-beta

Tracearr Live comes to Home, and download clients get a clearer overview and queue.
This update installs over 1.2.0-beta and keeps your connections.

### Added

- **Tracearr Live on Home** (#19). Add the optional module in Edit Home to see up
  to four live sessions, with transcodes first and playback details where available.
  Open a session for its details or use See all to open Tracearr's Live page.

### Changed

- **Download service overviews and queues.** qBittorrent, Transmission, SABnzbd
  and NZBGet bring transfers and problems together on their overview, with the
  queue a tap away. The queues share search, filters and sorting.
- **Release search and Needs you cards.** Refused releases are easier to scan and
  filter, and alerts bring their source and available actions into clearer view.

### Fixed

- **qBittorrent selection actions stay reachable** (#16). The selection count
  and actions fit on narrow screens and with larger text, including Delete torrents.

### Known limits

- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.
- **Authors find in your library only**: Readarr no longer offers a lookup to ask.
- **The Android code scanner** has been tried on an emulator, not yet on a phone.

## 1.2.0-beta

Problem reports through Seerr, a music library you can grow and walk from Cupola, and
selection on every library wall, with the fixes our testers and issues asked for. It
updates 1.1.0-beta in place: your connections stay.

### Added

- **Report a problem with a title, and follow it up** (#12). A title Seerr has on the
  server now has *Report a problem*: say what is wrong (Video, Audio, Subtitles or
  Other, each with an example), for a series the season and the episode, and in your
  own words. The report goes into Seerr's own issues, so it is the same report on the
  web. An episode's sheet reports a problem with that episode.
  - A household member finds their reports under their requests (*Your reports*), with
    who replied, and can reply, mark one as resolved, reopen it, or delete it while
    nobody has answered.
  - Whoever runs the server reads every open report in *Needs you*, on Seerr's Overview
    (*Open problems*) and on the title's page, with the files it could be about and a
    way to search a new release. They can reply, resolve, reopen or delete it, or open
    it in Seerr. Seerr's Issues tab shows each report's poster, episode and words, and
    opens it.
  - Every control follows Seerr's own permissions: one an account may not use stays
    in place, dimmed, and says why.
- **Add artists and albums to Lidarr from Cupola.** A search result that is not in your
  library opens a sheet that adds the artist with your root folder's defaults, then
  lands on the artist's page while Lidarr reads its albums. An album can be added on
  its own: Lidarr adds its artist too and monitors only that album.
- **Find in your library, on every wall.** Music, Movies, Series and Authors have a
  field that finds as you type in what the wall already holds (blind to case and
  accents). A second scope asks the service itself: Lidarr for artists and albums,
  Radarr and Sonarr for titles, each with the plus that adds what you do not have.
- **Select several titles and act on them together.** A long press, or *Select*, turns
  a library wall into a selection: Search, Monitor, a profile, or Remove, with the
  actions each service's editor accepts. On a phone the selection bar takes the place
  of the navigation bar. When a service refuses part of the set, the notice names who
  was refused, in the service's words, and Retry acts on those alone. Remove acts only
  on the selected titles the current filter shows, and a Search over more than fifty
  titles asks first, because the service searches them one by one and cannot be
  stopped.
- **A big music library is easier to walk.** On Lidarr's wall *Wanted* takes the place
  of *Missing*: the artists with at least one album released, monitored and not on
  disk, each saying how many. Every wall sorted by title gets an A–Z index on its
  right edge.
- **An artist's page sorts albums by kind and finds a track.** An artist with more than
  one kind of release gets pills (Albums, EPs, Singles, Concerts, Compilations,
  Soundtracks and more, each with its count), and *Find a track* searches the tracks of
  every album and opens the album the track is on.
- **More from your artists, and music in Discover's search.** Discover shows the albums
  Lidarr knows from artists you have and nobody monitors, and its search finds music
  too when Lidarr is set up: held albums in your library's words, the rest with the
  plus that adds them.
- **Filter Requests by state and by who asked.** Activity's Requests and Seerr's Requests
  tab get two filters, and the heading reads *41 of 348* while one narrows the list.
- **Hide what I have, on Discover's first page.** The switch now sits on the atrium too,
  and Trending, Coming soon and Because you watched leave out what is already on the
  server. Until you flip it, it starts from Seerr's own *Hide available media*
  setting.
- **Ready for the foldable iPhone Duo.** Cupola follows the Duo from the outer screen to
  the inner one while it runs, keeps its content clear of the sensor column, and opens
  dialogs in one half, away from the fold.
- **A smaller Android package for 64-bit phones.** Each release now carries
  `cupola-<version>-arm64-v8a.apk`, less than half the size, beside the universal
  `cupola-<version>.apk`. Both have the same signature and version, so a phone can move
  from one to the other without uninstalling.
- **CPU and memory on the Unraid Overview.** The System section now opens with the
  server's CPU load and memory in use (*41% · 26.4 of 64.0 GB*), read again every few
  seconds while you look at it. An Unraid whose API is too old to know them shows
  neither row, rather than a dash that never fills in.

### Changed

- **On Android, the code scanner no longer reports to Google.** *Copy from another
  device* now reads the other device's code with zxing-cpp, free software that runs
  on the phone and sends nothing, instead of Google's ML Kit, which sent Google
  usage data with no way to turn it off. Nothing changes on iPhone, iPad or Mac.
- **A long title takes two lines** beside *Request*, so titles that share a long
  beginning can be told apart. A collection's legend appears only when something is on
  its way or waiting, instead of repeating the headline.

### Fixed

- **Unraid shows its containers and figures again on Unraid 7.2 and later** (#14).
  We asked for the container list by a name Unraid's API dropped before 7.2, so the
  server refused the whole request and the Docker tab, the container count and the
  other readout figures all disappeared. We now ask the way the current API answers,
  and the figures no longer disappear together: if the containers cannot be read, the
  array's figures stay, and the other way round.
- **A failed download no longer asks you to fix an import** (#15). *Needs you* read every
  failed download in the arrs' history as *Could not import*, with a notification and a
  Fix that opened a manual import with nothing in it. When a download fails, Radarr,
  Sonarr and Lidarr have already set that release aside and are looking for another,
  so there is nothing to ask of you; History still says *Download failed*. A release a
  delay profile holds back now says when it starts (*Queued · starts in about 3 h*).
- **Seerr's Issues tab names its titles.** Every row read *Unknown media* on a real
  server, because Seerr's issue list carries no title. People are named by their Seerr
  display name, so a Jellyfin or Emby account no longer shows its email.
- **A switch that is off can be seen** in both themes.
- **An artist with no picture** on Lidarr's Overview shows a person, not a movie.

### Known limits

- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.
- **Authors find in your library only**: Readarr no longer offers a lookup to ask.
- **The new Android code scanner** has been tried on an emulator, not yet on a phone.

## 1.1.0-beta

Two new services in the Stream group, Emby and Tracearr, both tried on servers we use
every day, and what those servers taught us about Jellyfin and Plex too. It updates
1.0.0-beta.1 in place: your connections stay.

### Added

- **Emby, the eighteenth service.** Add an Emby server with its address and an API key
  and it gets the room Jellyfin has: Overview, Libraries, Users, Devices, Tasks and
  Activity. You see who is watching right now and what you left halfway, and you can
  pause, resume, stop or message a session. Titles open in the Emby app or in the
  browser, Emby answers the global search, and a title Seerr finds on Emby offers
  *Watch on Emby*, for a household member too, who keeps the simpler app.
- **Tracearr, the nineteenth service.** Add a Tracearr with its address and its public
  API key and it gets five tabs: Overview, Live, History, Users and Violations. Live
  shows every stream on the media servers Tracearr watches as it starts, moves and
  stops, and you can end one from there. A violation opens to what the rule saw, in
  numbers and never an address, and the grave ones appear in *Needs you*. *Now
  playing* on the Home puts Tracearr's streams in the same list as your Jellyfin's
  and Emby's, including the ones only Tracearr sees, and a title says who watched it
  (*Watched by*). Sign in as the owner and you can Acknowledge or Dismiss a violation
  from the app, and a *Flagged* notification tells you when Tracearr records a new
  one.
- **A wrong server now says so.** Point a connection at the address of another
  service and the form names the one that answered, and offers to set that one up
  with the same address.

- **Posters are named.** A media server's library, a title's contents and *Recently
  added* put the title and the year under each poster, so one without artwork is not
  a blank.

### Fixed

- **An episode Sonarr has no date for is no longer Missing** (#13). Sonarr sends no
  date for an episode announced without one (its *TBA*) and leaves it out of Wanted;
  we read the missing date as a past one. It now reads *No air date*, and counts
  neither as aired nor as missing.
- **A session control is shown only where the player takes it.** Jellyfin and Emby
  accept Pause, Stop and Message for any player and answer the same either way, so a
  TV app that never listens took a Pause and played on. Those controls now appear
  only for players that announce them, and after Pause or Stop the page says when the
  player did not obey.
- **A playback opens its title.** A stream in *Now playing* opens the title it plays,
  and Play leads on the server the title was opened from.
- **Plex names a 4K copy.** A title found on Plex says its copy's picture again
  (`2160p`), which Plex's search answer leaves out.
- **Media server rooms no longer flash** a placeholder for a frame on every refresh.
- **TrueNAS says a pool's state in words** (`Healthy`, `Degraded`, `Has errors`)
  instead of ZFS's raw `ONLINE`.
- **A title Seerr reads as Processing** no longer says Radarr already tracks it while
  Radarr's own row says it does not.
- **An episode code never splits** across two lines (`S2 E5`).
- **Dockge is recognised by its own page**, so a Tracearr at the address being
  checked is no longer taken for it.
- **The GitHub link in Settings** opens the repository under its current name.

### Known limits

- **Tracearr** needs version 2.7.0 or newer. History has no filter by library,
  because Tracearr's history does not offer one, and Live has no filters yet.

## 1.0.0-beta.1

The first release of Cupola, published as a beta. Everything before it was published
as Seekarr (up to 0.8.0) and covered five services; this one is a new app rather than
an update. The [release notes](https://github.com/matthw-labs/cupola/releases/tag/v1.0.0-beta.1)
go through every area in detail.

### Coming from Seekarr

- Cupola installs **beside** Seekarr and starts empty: the Android package changed
  from `labs.matthw.seekarr` to `com.matthwlabs.cupola`, and the Apple bundle ids
  changed too. Add your services again (same addresses, same API keys), check that
  they answer, then uninstall Seekarr. *Set up another device* copies them to the
  next device.
- **Obtainium:** remove the Seekarr entry and add Cupola as a new app.
- The minimums went up: Android 7.0 (was 6.0), iOS 17, and macOS 12 on an Apple
  silicon Mac (Seekarr also ran on Intel Macs and on macOS 10.15).
- Cupola is released under Apache 2.0; Seekarr 0.8.0 and earlier stay under MIT
  (see `NOTICE`).

### What is in it

- **17 services in one app:** Seerr, Radarr, Sonarr, Lidarr, Readarr, Bazarr,
  qBittorrent, Transmission, SABnzbd, NZBGet, Prowlarr, Jellyfin, Plex, TrueNAS,
  Unraid, Dockge and Nginx Proxy Manager. The README says, per service, how far
  Cupola goes and whether we have tested it against a real instance.
- **Home:** what arrived, what comes out next, what you were halfway through and what
  needs you, as modules you keep, order or leave out.
- **Discover:** trending, a calendar, every way in (genres, networks, studios,
  people, decades, moods), one search across Seerr, the arrs, Jellyfin and Plex, and
  one page per title to decide and act on it.
- **Activity:** *Needs you* says what went wrong in plain words and leads with the
  way out; downloads from all four clients sit in one list, and a client whose
  figures stop coming back says how old they are.
- **Stack:** every service in its own room, with an Overview and its own tabs.
  Add movies and series from the app, and choose a release in a search that waits
  for you in Activity.
- **For the household:** a member signs in to Seerr with their own account and gets
  Home, Discover and their requests, without the operator's controls.
- **At home and away:** a second address per connection, Cloudflare Access service
  tokens, proxy passwords or custom headers, and self-signed certificates trusted on
  first use and pinned per host.
- **A new device in one code:** *Set up another device* copies every connection over
  your home network, encrypted. *Invite someone* hands a household member the way to
  your Seerr, never its API key.
- **Widgets and notifications** on iOS and Android, worked out on the phone itself:
  no push server. Notifications are off until you turn them on.
- **Phone first, then tablet and desktop**, light and dark, large text, VoiceOver and
  TalkBack. No server at hand? *Explore a demo home* on the first screen.

### Install

| Platform | Get it | Notes |
| --- | --- | --- |
| iPhone, iPad | TestFlight | The link is in the release notes. iOS 17. |
| iPhone, iPad | unsigned `.ipa` | Sideload with AltStore, SideStore or Sideloadly. With a free Apple ID the install lasts **7 days**, and the widgets may stay empty. |
| Android | `.apk` | Android 7.0. Allow installs from unknown sources, or use Obtainium. |
| macOS | `.dmg` | macOS 12, Apple silicon. Signed with a Developer ID and notarized by Apple. |
| Windows | `.zip` | Built by GitHub Actions and not signed: SmartScreen asks once. |
| Linux | `.tar.gz` | Built by GitHub Actions; needs GTK 3 and libsecret. |

`SHA256SUMS` on the release lists the digest of every file, taken from the copies a
reader downloads.

### Known limits

- **Unraid** is tested against recorded answers from its API, never against a real
  server: we do not run one. A report from someone who does is very welcome.
- **Plex, Bazarr, Readarr, TrueNAS and Nginx Proxy Manager** have been read against
  real instances, but not every action has been run against one.
- **Readarr is manage only:** no adding authors, because Readarr is retired and its
  metadata service no longer answers. **Bazarr** is mostly read.
- **TrueNAS** needs SCALE 25.04 or later.
- **Background refresh is the operating system's call.** Widgets and notifications
  update when iOS or Android lets the app run, which can be hours apart on iOS.
- **Windows and Linux** builds are made by CI and we have not run them ourselves.
- **English only**, by design.
