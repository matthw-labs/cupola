// Other apps people search for, described only by what their own website and
// store listing say, with the sources and the day they were read. When a fact
// is not on those pages it is left out rather than guessed. Re-check every
// row before changing `checked`.

import { ServiceCount, serviceCount } from '../lib/repo';

export interface Fact {
  label: string;
  them: string;
  cupola: string;
}

export interface Rival {
  id: string;
  name: string;
  /** The <title>. */
  title: string;
  /** What the page answers, as its H1. */
  heading: string;
  description: string;
  /** The answer, first sentence of the page. */
  lede: string;
  checked: string;
  facts: Fact[];
  /** Where the other app is ahead, said plainly. */
  ahead: string[];
  /** Where Cupola stands out, said first. */
  differs: string[];
  moving: string[];
  sources: { label: string; url: string }[];
}

const cupola = {
  platforms: 'iPhone, iPad, Android and Mac; Windows and Linux builds not yet tested on real machines',
  price: 'Free, nothing to unlock',
  source: 'Open source, Apache License 2.0',
  account: 'None. Your services keep their own sign-in',
};

export const rivals: Rival[] = [
  {
    id: 'nzb360',
    name: 'nzb360',
    title: 'nzb360 for iOS? A free alternative for iPhone · Cupola',
    heading: 'Looking for nzb360 on iPhone?',
    description:
      'There is no nzb360 for iOS: it is Android only, with a paid Pro upgrade. Cupola is free and open source, on iPhone, iPad, Mac and Android.',
    lede: 'There is no nzb360 for iPhone or iPad: it runs only on Android. Cupola does much of the same on iPhone, iPad and Mac as well as Android, and it is free and open source.',
    checked: '8 December 2026',
    facts: [
      { label: 'Platforms', them: 'Android', cupola: cupola.platforms },
      { label: 'Price', them: 'Free to install, with a paid Pro upgrade', cupola: cupola.price },
      { label: 'Source code', them: 'No public source found', cupola: cupola.source },
      { label: 'Around since', them: '2012', cupola: '2026 as Cupola, earlier as Seekarr' },
      {
        label: 'Download clients',
        them: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, µTorrent, rTorrent',
        cupola: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge',
      },
      {
        label: 'Media and requests',
        them: 'Sonarr, Radarr, Lidarr, Bazarr, Seerr, Chaptarr, Sick Beard',
        cupola: 'Sonarr, Radarr, Lidarr, Readarr (Bookshelf too), Bazarr, Seerr (with sign-in for household members)',
      },
      { label: 'Indexers', them: 'Prowlarr, NZBHydra2, Jackett, Newznab', cupola: 'Prowlarr' },
      {
        label: 'Server and streaming',
        them: 'Unraid, Docker containers, Tautulli, Tracearr',
        cupola: 'Unraid, TrueNAS, Proxmox VE, Dockge, Portainer, Dockhand, Komodo, Arcane, Nginx Proxy Manager, Jellyfin, Plex and Emby sessions, Tracearr',
      },
    ],
    ahead: [
      'Around since 2012, with more than 800,000 downloads and a 4.9 rating on Google Play.',
      'More download clients and indexers: µTorrent, rTorrent, NZBHydra2, Jackett and Newznab.',
      'Wake-on-LAN and Tautulli.',
    ],
    differs: [
      'On iPhone, iPad and Mac, as well as Android.',
      'Free and open source, with nothing to unlock.',
      'Reaches the server underneath: TrueNAS, Dockge and Nginx Proxy Manager.',
      'Family members can request with their own Seerr account.',
    ],
    moving: [
      'Cupola does not import nzb360 settings: add each connection again with the same address and key.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'nzb360 website', url: 'https://nzb360.com/' },
      { label: 'nzb360 on Google Play', url: 'https://play.google.com/store/apps/details?id=com.kevinforeman.nzb360' },
    ],
  },
  {
    id: 'helmarr',
    name: 'Helmarr',
    title: 'Helmarr for Android? A free alternative · Cupola',
    heading: 'Looking for Helmarr on Android?',
    description:
      'There is no Helmarr for Android: it is Apple only, needs iOS 26 and sells paid tiers. Cupola is free and open source, on Android, iPhone and Mac from iOS 17.',
    lede: 'There is no Helmarr for Android: it runs only on Apple devices, needs iOS 26, and charges for its paid tiers. Cupola is free and open source, runs on Android as well as iPhone, iPad and Mac, and works back to iOS 17.',
    checked: '8 December 2026',
    facts: [
      { label: 'Platforms', them: 'iPhone, iPad and Mac', cupola: cupola.platforms },
      { label: 'Oldest system', them: 'iOS 26', cupola: 'iOS 17, Android 7, macOS 12 (Apple silicon)' },
      {
        label: 'Price',
        them: 'Free to install, with paid in-app purchases',
        cupola: cupola.price,
      },
      { label: 'Source code', them: 'No public source found', cupola: cupola.source },
      {
        label: 'Data collected by the app',
        them: 'Usage data for analytics and crash data, not linked to you (App Store privacy label)',
        cupola: 'None: we collect nothing, and the code scanner runs on the device',
      },
      {
        label: 'Media and requests',
        them: 'Sonarr, Radarr, Lidarr, Bazarr, Seerr, Overseerr, Jellyseerr, Wizarr',
        cupola: 'Sonarr, Radarr, Lidarr, Readarr (Bookshelf too), Bazarr, Seerr (with sign-in for household members)',
      },
      {
        label: 'Download clients and indexers',
        them: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, rTorrent, Prowlarr, NZBHydra2, Jackett',
        cupola: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, Prowlarr',
      },
      {
        label: 'Streaming and server',
        them: 'Plex, Emby, Tautulli, Jellystat, Tracearr, Tdarr, Unraid, SSH',
        cupola: 'Jellyfin, Plex, Emby, Tracearr, Unraid, TrueNAS, Proxmox VE, Dockge, Portainer, Dockhand, Komodo, Arcane, Nginx Proxy Manager',
      },
    ],
    ahead: [
      'More services in places: Tdarr, rTorrent, NZBHydra2, Jackett, Tautulli, Jellystat and Wizarr.',
      'An SSH client built in.',
      'A strong App Store record: 4.7 out of 5 from 202 ratings when we checked.',
    ],
    differs: [
      'On Android as well as iPhone, iPad and Mac, and on iOS 17 or later.',
      'Free and open source: no subscription, nothing to unlock.',
      'On iPhone, iPad and Mac, collects nothing, not even anonymous analytics.',
      'Reaches TrueNAS, Dockge and Nginx Proxy Manager, and family members can request with their own Seerr account.',
    ],
    moving: [
      'Cupola does not import Helmarr settings: add each connection again with the same address and key, plus an away address if you use one.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'Helmarr website', url: 'https://helmarr.com/' },
      { label: 'Helmarr on the App Store', url: 'https://apps.apple.com/app/id1638624921' },
    ],
  },
  {
    id: 'lunasea',
    name: 'LunaSea',
    title: 'A LunaSea alternative for Radarr, Sonarr and more · Cupola',
    heading: 'Coming from LunaSea.',
    description:
      'LunaSea published its final release and was archived. Cupola covers the same services and more, and it is free, open source and still developed.',
    lede: 'LunaSea is no longer developed: it published a final release and was archived. Cupola does the same job for Radarr, Sonarr and the download clients, goes further, and keeps improving.',
    checked: '8 December 2026',
    facts: [
      { label: 'Status', them: 'Final release, v11.0.0, on 3 April 2025; repository archived', cupola: 'Actively developed' },
      { label: 'Source code', them: 'On GitHub, archived', cupola: cupola.source },
      { label: 'Platforms', them: 'No longer updated for new system versions', cupola: cupola.platforms },
    ],
    ahead: [],
    differs: [
      'Actively developed, on iPhone, iPad, Android and Mac.',
      'Goes further: Seerr, Prowlarr, Bazarr, Jellyfin, Plex, Emby and the server underneath.',
      'Built around what needs you: Home shows what arrived and what is stuck, and every fault comes with its fix.',
      'Each service still has its own screens when you want the details.',
    ],
    moving: [
      'Cupola cannot read LunaSea\'s settings or backups: set each connection up again with the same address and key.',
      'There is no Tautulli or Wake-on-LAN. Cupola reads sessions from Jellyfin, Plex and Emby directly.',
    ],
    sources: [{ label: 'LunaSea releases on GitHub', url: 'https://github.com/JagandeepBrar/LunaSea/releases' }],
  },
  {
    id: 'ruddarr',
    name: 'Ruddarr',
    title: 'A Ruddarr alternative, also on Android · Cupola',
    heading: 'Comparing Ruddarr and Cupola.',
    description:
      `Ruddarr covers Radarr and Sonarr on iOS 26. Cupola covers ${serviceCount()} services, runs on Android and iOS 17, and is free with no subscription.`,
    lede: 'Ruddarr is a polished, open-source app for Radarr and Sonarr on iPhone and iPad, from iOS 26. Cupola covers twenty-three more services, runs on Android and older iPhones, and is free with nothing to subscribe to.',
    checked: '8 December 2026',
    facts: [
      {
        label: 'Platforms',
        them: 'iPhone and iPad; on Apple silicon Macs as an iPad app, which the App Store lists as not verified for macOS',
        cupola: cupola.platforms,
      },
      { label: 'Oldest system', them: 'iOS 26', cupola: 'iOS 17, Android 7, macOS 12 (Apple silicon)' },
      { label: 'Price', them: 'Free. Notifications need Ruddarr+, a paid in-app subscription', cupola: cupola.price },
      { label: 'Source code', them: 'Open source, MIT License', cupola: cupola.source },
      { label: 'Around since', them: '2024 (first release in April)', cupola: '2026 as Cupola, earlier as Seekarr' },
      {
        label: 'Services',
        them: 'Radarr and Sonarr',
        cupola: `${ServiceCount()}: Radarr, Sonarr, Lidarr, Readarr, Bazarr, Seerr, Prowlarr, five download clients, Jellyfin, Plex, Emby, Tracearr and the server underneath`,
      },
      { label: 'Languages', them: 'English and seven more', cupola: 'English only' },
    ],
    ahead: [
      'Fine-grained push notifications (with Ruddarr+), Siri Shortcuts, Spotlight and iCloud sync.',
      'Translated into eight languages; Cupola is English only.',
      'A long App Store record: 4.9 out of 5 from 798 ratings when we checked.',
    ],
    differs: [
      `${ServiceCount()} services instead of two: Seerr, Lidarr, Bazarr, Prowlarr, download clients, Jellyfin, Plex, Emby, Tracearr and your server.`,
      'On Android too, and on iPhones back to iOS 17.',
      'Notifications are free: your phone checks your services itself.',
      'Family members can request with their own Seerr account.',
    ],
    moving: [
      'Cupola does not import Ruddarr settings: add Radarr and Sonarr again with the same address and key.',
      'Custom headers for your reverse proxy go in each connection\'s access settings.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'Ruddarr on GitHub', url: 'https://github.com/ruddarr/app' },
      { label: 'Ruddarr on the App Store', url: 'https://apps.apple.com/app/ruddarr/id6476240130' },
    ],
  },
  {
    id: 'arrmatey',
    name: 'ArrMatey',
    title: 'An ArrMatey alternative for iPhone, Android and Mac · Cupola',
    heading: 'Comparing ArrMatey and Cupola.',
    description:
      'ArrMatey is on Android, and on iPhone as a file you sideload. Cupola installs on iPhone, iPad and Mac from a public beta, and on Android from an APK.',
    lede: 'ArrMatey is an open-source arr client for Android, also offered for iPhone as an .ipa file you sideload. Cupola installs on iPhone, iPad and Mac from a public TestFlight beta and on Android from an APK, and reaches the server underneath: TrueNAS, Unraid, Dockge and Nginx Proxy Manager.',
    checked: '8 December 2026',
    facts: [
      { label: 'Platforms', them: 'Android (F-Droid, Obtainium or the APK); iPhone as an .ipa file you sideload', cupola: cupola.platforms },
      { label: 'Price', them: 'No price stated; donation links', cupola: cupola.price },
      { label: 'Source code', them: 'Open source, MIT License', cupola: cupola.source },
      { label: 'Around since', them: '2026 (first release in February, 1.0 in November)', cupola: '2026 as Cupola, earlier as Seekarr' },
      {
        label: 'Media and requests',
        them: 'Sonarr, Radarr, Lidarr, Bookshelf, Listenarr, Kapowarr, Chaptarr, Seerr, Bazarr',
        cupola: 'Sonarr, Radarr, Lidarr, Readarr (Bookshelf too), Bazarr, Seerr (with sign-in for household members)',
      },
      {
        label: 'Download clients and indexers',
        them: 'qBittorrent, Transmission, Deluge, rTorrent, SABnzbd, NZBGet, Prowlarr',
        cupola: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, Prowlarr',
      },
      {
        label: 'Streaming and server',
        them: 'Plex, Jellyfin and Emby libraries, Tautulli, Tracearr',
        cupola: 'Jellyfin, Plex and Emby sessions, Tracearr, TrueNAS, Unraid, Proxmox VE, Dockge, Portainer, Dockhand, Komodo, Arcane, Nginx Proxy Manager',
      },
    ],
    ahead: [
      'More media apps: Listenarr, Kapowarr and Chaptarr, plus rTorrent and Tautulli.',
      'Browses your Plex, Jellyfin and Emby libraries, with playback controls.',
      'A dashboard you arrange yourself, and import and export of settings.',
    ],
    differs: [
      'Installs on iPhone, iPad and Mac from a public TestFlight beta, with no sideloading.',
      'Reaches your server: TrueNAS, Unraid, Dockge and Nginx Proxy Manager.',
      'Family members can request with their own Seerr account.',
    ],
    moving: [
      'Cupola does not import ArrMatey settings: add each connection again with the same address and key or password.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'ArrMatey on GitHub', url: 'https://github.com/owenlejeune/arrmatey' },
      { label: 'ArrMatey releases', url: 'https://github.com/owenlejeune/arrmatey/releases' },
      { label: 'ArrMatey on F-Droid', url: 'https://f-droid.org/packages/com.dnfapps.arrmatey/' },
    ],
  },
  {
    id: 'dashboarr',
    name: 'Dashboarr',
    title: 'A Dashboarr alternative for iPhone, Android and Mac · Cupola',
    heading: 'Comparing Dashboarr and Cupola.',
    description:
      'Dashboarr covers 32 services and is in both app stores. Cupola goes further into TrueNAS, adds Dockge, and gives everyone else at home a simpler app.',
    lede: 'Dashboarr and Cupola have a lot in common: both are free and open source, need no account, and run on iPhone and Android. Dashboarr covers more services and is in both app stores. Cupola goes further into TrueNAS, reaches Dockge and Nginx Proxy Manager, has its own Mac app, and gives everyone else at home a simpler one.',
    checked: '21 December 2026',
    facts: [
      {
        label: 'Platforms',
        them: 'iPhone, iPad and Android; on Apple silicon Macs as an iPad app, which the App Store lists as not verified for macOS',
        cupola: cupola.platforms,
      },
      {
        label: 'Where you get it',
        them: 'App Store, Google Play or an APK',
        cupola: 'Public TestFlight beta on iPhone, iPad and Mac; an APK on Android',
      },
      { label: 'Price', them: 'Free, no in-app purchases', cupola: cupola.price },
      { label: 'Source code', them: 'Open source, GPL-3.0', cupola: cupola.source },
      {
        label: 'Media and requests',
        them: 'Sonarr, Radarr, Lidarr, Bindery, Bazarr, Navidrome, Maintainerr, Seerr (API key or your own account)',
        cupola: 'Sonarr, Radarr, Lidarr, Readarr (Bookshelf too), Bazarr, Seerr (API key, or a simpler app for household members)',
      },
      {
        label: 'Download clients and indexers',
        them: 'qBittorrent, Transmission, Deluge, rTorrent, SABnzbd, NZBGet, Prowlarr, Jackett, NZBHydra2, Autobrr, Cleanuparr',
        cupola: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, Prowlarr',
      },
      {
        label: 'Streaming',
        them: 'Plex, Jellyfin, Emby, Tautulli, Tracearr, Jellystat, Tdarr',
        cupola: 'Jellyfin, Plex, Emby, Tracearr',
      },
      {
        label: 'Server and network',
        them: 'Unraid, TrueNAS (read-only: system information and pool health), Glances, Beszel, Pi-hole, AdGuard Home',
        cupola: 'TrueNAS (pools, snapshots, shares, apps, settings and updates), Unraid, Proxmox VE, Dockge, Portainer, Dockhand, Komodo, Arcane, Nginx Proxy Manager',
      },
      {
        label: 'Notifications',
        them: 'While the app is open; with it closed, through a companion backend you host',
        cupola: 'With the app closed and no backend: your phone checks your services itself, as often as the system allows',
      },
      {
        label: 'Self-signed certificates',
        them: 'A switch that allows invalid certificates for that hostname',
        cupola: 'Asks once, then trusts only that certificate on that address',
      },
    ],
    ahead: [
      'In the App Store and on Google Play, with no beta to join.',
      'More services: rTorrent, Jackett, NZBHydra2, Tautulli, Pi-hole, AdGuard Home and others, 32 in all.',
      'Several dashboards you compose yourself, an encrypted backup file, and Wake-on-LAN.',
      'Instant push notifications, if you host its backend.',
    ],
    differs: [
      'A simpler app for everyone else at home: they sign in with their own Seerr account and see what is ready, Discover and their requests. You invite them with a link or a QR code.',
      'TrueNAS you can manage, not only read: apps, snapshots, shares, settings and updates.',
      'Dockge stacks and Nginx Proxy Manager hosts, which Dashboarr does not list.',
      'Faults come with their fix: a stuck download offers another release, a disk with errors offers the scrub.',
      'Its own Mac app, signed and notarized.',
    ],
    moving: [
      'Cupola does not import Dashboarr\'s settings file: add each connection again with the same address and key. A local and a remote address become the home and away addresses of one connection.',
      'Nothing changes on your server, so you can keep both apps while you decide.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'Dashboarr on GitHub', url: 'https://github.com/RenzoBeux/Dashboarr' },
      { label: 'Dashboarr website and guide', url: 'https://renzobeux.github.io/Dashboarr/' },
      { label: 'Dashboarr on the App Store', url: 'https://apps.apple.com/us/app/dashboarr/id6762170117' },
      { label: 'Dashboarr on Google Play', url: 'https://play.google.com/store/apps/details?id=com.dashboarr.app' },
    ],
  },
  {
    id: 'atrium',
    name: 'Atrium',
    title: 'Atrium for iPhone? A free, open-source alternative · Cupola',
    heading: 'Looking for Atrium on iPhone?',
    description:
      'There is no Atrium download for iPhone: it is an Android app. Cupola is free and open source too, on iPhone, iPad, Mac and Android, and reaches TrueNAS.',
    lede: 'Atrium is an open-source app for Android, and its makers say there will be no iPhone download. Cupola is free and open source too, and runs on iPhone, iPad and Mac as well as Android. It covers fewer services than Atrium, but reaches TrueNAS, Dockge and Nginx Proxy Manager, which Atrium does not list.',
    checked: '21 December 2026',
    facts: [
      {
        label: 'Platforms',
        them: 'Android. For iPhone there is only source code to build yourself, never run on a real device',
        cupola: cupola.platforms,
      },
      {
        label: 'Where you get it',
        them: 'F-Droid, or the APK from GitHub',
        cupola: 'Public TestFlight beta on iPhone, iPad and Mac; an APK on Android',
      },
      { label: 'Oldest system', them: 'Android 7', cupola: 'iOS 17, Android 7, macOS 12 (Apple silicon)' },
      { label: 'Price', them: 'No price stated; a donation link', cupola: cupola.price },
      { label: 'Source code', them: 'Open source, GPL-3.0 or later', cupola: cupola.source },
      {
        label: 'Media and requests',
        them: 'Sonarr, Radarr, Lidarr, Bazarr, Navidrome, Ombi, Seerr (API key, or a Seerr, Jellyfin or Emby account)',
        cupola: 'Sonarr, Radarr, Lidarr, Readarr (Bookshelf too), Bazarr, Seerr (API key, or a simpler app for household members, Plex accounts included)',
      },
      {
        label: 'Download clients and indexers',
        them: 'qBittorrent, Transmission, Deluge, rTorrent, aria2, slskd, SABnzbd, NZBGet, Prowlarr, Cleanuparr',
        cupola: 'SABnzbd, NZBGet, qBittorrent, Transmission, Deluge, Prowlarr',
      },
      {
        label: 'Streaming',
        them: 'Plex, Jellyfin and Emby libraries with remote control, Tautulli, Tracearr',
        cupola: 'Jellyfin, Plex and Emby sessions and libraries, Tracearr',
      },
      {
        label: 'Server and network',
        them: 'Unraid, Glances, Beszel, dashdot, Gluetun, AdGuard Home, Technitium DNS, Speedtest Tracker, MySpeed, Gotify',
        cupola: 'TrueNAS, Unraid, Proxmox VE, Dockge, Portainer, Dockhand, Komodo, Arcane, Nginx Proxy Manager',
      },
    ],
    ahead: [
      'On F-Droid, with a build anyone can reproduce.',
      'More services, 32 in all: rTorrent, slskd, Ombi, Navidrome, Tautulli, AdGuard Home and others, a few of them in beta.',
      'Controls playback on Plex, Jellyfin and Emby players.',
      'Takes a magnet link or .torrent file from the share menu, and exports your settings to a file.',
      'Client certificates (mutual TLS), a SOCKS5 or HTTP proxy, and Wake-on-LAN.',
    ],
    differs: [
      'On iPhone, iPad and Mac, as well as Android.',
      'Reaches TrueNAS, Dockge and Nginx Proxy Manager.',
      'A simpler app for everyone else at home: they sign in with their own Seerr account, Plex included, and see what is ready, Discover and their requests.',
      'Faults come with their fix: a stuck download offers another release, a disk with errors offers the scrub.',
    ],
    moving: [
      'Cupola does not import Atrium profiles: add each connection again with the same address and key. The LAN and WAN addresses become the home and away addresses of one connection.',
      'Custom headers for your reverse proxy go in each connection\'s access settings.',
      'Test each connection before you save it. If it fails, Cupola tells you why.',
    ],
    sources: [
      { label: 'Atrium on GitHub', url: 'https://github.com/retransmit/Atrium' },
      { label: 'Atrium\'s status page', url: 'https://github.com/retransmit/Atrium/blob/development/STATUS.md' },
      { label: 'Atrium on F-Droid', url: 'https://f-droid.org/packages/app.atrium/' },
    ],
  },
];
