// Every page's name, words for search and social cards, and the title that
// lights its card. The OG images, the sitemap order in llms.txt and the
// related links all read from here.
import type { LightId } from './titles';
import { rivals } from './rivals';
import { ServiceCount, services, type Category } from '../lib/repo';

export interface Page {
  path: string;
  slug: string;
  /** Short name, for links and breadcrumbs. */
  name: string;
  /** The <title>. */
  title: string;
  /** What the page answers, shown on its social card. */
  heading: string;
  description: string;
  light: LightId;
}

export const pages = {
  home: {
    path: '/',
    slug: 'home',
    name: 'Cupola',
    title: 'Cupola: Radarr, Sonarr and Seerr app for iPhone and Android',
    heading: 'A Cupola over your server.',
    description: 'A free, open-source app for Radarr, Sonarr, Seerr, qBittorrent and the rest of your self-hosted media stack. iPhone, Android and Mac. No account, no cloud.',
    light: 'singularity',
  },
  services: {
    path: '/services/',
    slug: 'services',
    name: 'Services',
    title: 'Cupola services: Radarr, Sonarr, Seerr, qBittorrent, TrueNAS',
    heading: `${ServiceCount()} services, tested honestly.`,
    description: 'Every service Cupola connects to, what it can do with each, how it signs in, and whether it has been verified against a real, running instance.',
    light: 'lamp',
  },
  install: {
    path: '/install/',
    slug: 'install',
    name: 'Install',
    title: 'Install Cupola on iPhone, Android, Mac, Windows and Linux',
    heading: 'Get Cupola on every device you use.',
    description: 'Install Cupola: the TestFlight beta on iPhone, iPad and Mac, the APK on Android, the dmg, Windows and Linux builds. No server at hand? It opens a demo home.',
    light: 'spring',
  },
  privacy: {
    path: '/privacy/',
    slug: 'privacy',
    name: 'Privacy',
    title: 'Privacy and security · Cupola',
    heading: 'Your data stays with you.',
    description: 'Cupola talks straight to your own services. How it stores keys, pins self-signed certificates, which other hosts it contacts, and why the code scanner sends nothing.',
    light: 'lamp',
  },
  faq: {
    path: '/faq/',
    slug: 'faq',
    name: 'FAQ',
    title: 'Questions about Cupola, answered',
    heading: 'Questions, answered plainly.',
    description: 'Does Cupola need an account? Does it work away from home, with Overseerr and Jellyseerr, with self-signed certificates? Is it free? The answers, in one place.',
    light: 'lamp',
  },
  arr: {
    path: '/radarr-sonarr-app/',
    slug: 'radarr-sonarr-app',
    name: 'Radarr and Sonarr',
    title: 'Radarr and Sonarr app for iPhone and Android · Cupola',
    heading: 'Radarr, Sonarr and Lidarr, on your phone.',
    description: 'A free, native Radarr, Sonarr, Lidarr and Readarr app for iPhone, Android and Mac: libraries, calendar, queue, interactive search and manual import.',
    light: 'tos',
  },
  seerr: {
    path: '/seerr-requests/',
    slug: 'seerr-requests',
    name: 'Requests with Seerr',
    title: 'Overseerr and Jellyseerr app for iPhone and Android · Cupola',
    heading: 'Requests for everyone at home.',
    description: 'Seerr, Overseerr and Jellyseerr as a native app: Discover, requests and approvals for the admin, and a simpler app for everyone else at home.',
    light: 'sintel',
  },
  downloads: {
    path: '/download-clients/',
    slug: 'download-clients',
    name: 'Download clients',
    title: 'qBittorrent, SABnzbd and NZBGet from your phone · Cupola',
    heading: 'Every download in one list.',
    description: 'qBittorrent, Transmission, Deluge, SABnzbd, NZBGet and Prowlarr from iPhone or Android: one live queue, stuck downloads explained, and speed limits.',
    light: 'charge',
  },
  stream: {
    path: '/jellyfin-plex/',
    slug: 'jellyfin-plex',
    name: 'Jellyfin and Plex',
    title: 'Jellyfin, Plex and Emby sessions on your phone · Cupola',
    heading: 'Who is watching, and why it is transcoding.',
    description: 'See who is watching on Jellyfin, Plex and Emby, why a stream transcodes, and pause, stop or message a session from your phone. Libraries, devices and tasks too.',
    light: 'sintel',
  },
  homelab: {
    path: '/homelab/',
    slug: 'homelab',
    name: 'NAS and homelab',
    title: 'TrueNAS, Proxmox and Portainer on your phone · Cupola',
    heading: 'Your server, in the same app.',
    description: 'TrueNAS pools, Proxmox VE and Unraid machines, Dockge, Portainer, Dockhand, Komodo and Arcane stacks, Nginx Proxy Manager: the box under your media apps.',
    light: 'lamp',
  },
  alternatives: {
    path: '/alternatives/',
    slug: 'alternatives',
    name: 'Alternatives',
    title: 'Cupola compared with nzb360, LunaSea, Ruddarr and more',
    heading: 'Cupola and the other apps.',
    description: 'Cupola next to nzb360, Helmarr, LunaSea, Ruddarr, ArrMatey, Dashboarr and Atrium: platforms, price, source code and services, from each app\'s own pages.',
    light: 'lamp',
  },
  away: {
    path: '/away-from-home/',
    slug: 'away-from-home',
    name: 'Away from home',
    title: 'Radarr, Sonarr and your NAS away from home · Cupola',
    heading: 'Your server, away from home.',
    description: 'How to reach Radarr, Sonarr, Jellyfin and your NAS from your phone when you are out: Tailscale, WireGuard, a reverse proxy or a Cloudflare Tunnel, step by step.',
    light: 'cosmos',
  },
  changelog: {
    path: '/changelog/',
    slug: 'changelog',
    name: 'What\'s new',
    title: 'What\'s new in Cupola: release notes',
    heading: 'What\'s new in Cupola.',
    description: 'The notes of every Cupola release, from the latest back to 1.0: what was added, changed and fixed, and how to hear about the next one.',
    light: 'sprite',
  },
  contribute: {
    path: '/contribute/',
    slug: 'contribute',
    name: 'Contribute',
    title: 'Contribute to Cupola',
    heading: 'Help make it work on your stack too.',
    description: 'Cupola is open source. The most useful help is a report from a service you run; then accessibility, integrations and code. Here is how.',
    light: 'lamp',
  },
  press: {
    path: '/press/',
    slug: 'press',
    name: 'Press kit',
    title: 'Press kit · Cupola',
    heading: 'Writing about Cupola?',
    description: 'Cupola described in a line and in a paragraph, screenshots to download, the mark, the tagline, and the facts worth checking.',
    light: 'lamp',
  },
  credits: {
    path: '/credits/',
    slug: 'credits',
    name: 'Credits',
    title: 'Credits and trademarks · Cupola',
    heading: 'Credits.',
    description: 'The open movies that light this site, the typefaces, and the trademarks of the services Cupola connects to.',
    light: 'lamp',
  },
} satisfies Record<string, Page>;

export type PageId = keyof typeof pages;

/** One page per app in rivals.ts, at /alternatives/<id>/. */
export const rivalPages: Page[] = rivals.map((r) => ({
  path: `/alternatives/${r.id}/`,
  slug: `alternative-${r.id}`,
  name: r.name,
  title: r.title,
  heading: r.heading,
  description: r.description,
  light: 'spring',
}));

const serviceLight: Record<Category, LightId> = { Media: 'tos', Downloads: 'charge', Stream: 'sintel', Infrastructure: 'lamp' };

// Where people search for a service in their own words, its page answers in
// them. Seerr's searches ask for an iOS app or an APK. Download clients are
// searched as "<client> android": most of those people want the client itself,
// so the title says remote and the description says the client stays on the
// server. Searches name Android first and often ask for an APK, so the default
// does too.
const serviceSearch: Partial<Record<string, Pick<Page, 'title' | 'description'> & Partial<Pick<Page, 'heading'>>>> = {
  seerr: {
    title: 'Seerr app for iPhone and Android (APK) · Cupola',
    heading: 'Seerr, on iPhone and Android.',
    description:
      'A free, open-source app for Seerr, Overseerr and Jellyseerr on iPhone, iPad, Android (APK) and Mac. Discover, request, approve, and follow the download.',
  },
  ...remote('transmission', 'labels, Slow mode'),
  ...remote('deluge', 'labels, speed limits'),
  ...remote('sabnzbd', 'history, servers'),
  ...remote('nzbget', 'history, feeds'),
  qbittorrent: {
    title: 'qBittorrent remote for Android and iPhone · Cupola',
    heading: 'qBittorrent, on Android and iPhone.',
    description:
      'qBittorrent stays on your server; Cupola is a free, open-source remote for it on Android (APK), iPhone and Mac. Add magnets, set limits, fix stuck downloads.',
  },
};

function remote(id: string, also: string): Record<string, Pick<Page, 'title' | 'description'>> {
  const name = services().find((s) => s.id === id)?.name ?? id;
  return {
    [id]: {
      title: `${name} remote for Android and iPhone · Cupola`,
      description: `${name} stays on your server; Cupola is a free, open-source remote for it on Android (APK), iPhone and Mac: live queue, ${also}.`,
    },
  };
}

/**
 * Services whose page is written by hand, in src/pages/services/<id>.astro,
 * because people search for them by name. The others share [id].astro.
 */
export const written = ['qbittorrent', 'seerr'];

/** One page per service in the README, at /services/<id>/. */
export const servicePages: Page[] = services().map((s) => ({
  path: `/services/${s.id}/`,
  slug: `service-${s.id}`,
  name: s.name,
  title: serviceSearch[s.id]?.title ?? `${s.name} app for Android and iPhone · Cupola`,
  heading: serviceSearch[s.id]?.heading ?? `${s.name}, from your phone.`,
  description:
    serviceSearch[s.id]?.description ??
    `Manage ${s.name} from Android (APK), iPhone or Mac with Cupola, free and open source: what it can do, how to connect it, and how well it is tested.`,
  light: serviceLight[s.category],
}));

export const allPages: Page[] = [...Object.values(pages), ...rivalPages, ...servicePages];
