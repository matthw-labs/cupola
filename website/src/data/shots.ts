// Real screens of Cupola, captured from its demo home: the invented household
// that opens from the first screen, with artwork from the Blender open movies.
// The files are in public/shots: phones at 780 × 1688, the Mac at 2160 × 1350.
import { existsSync } from 'node:fs';
import { inSite } from '../lib/paths';
import { services } from '../lib/repo';

const screens = {
  home: 'Home: a movie that just arrived, what you were halfway through, and a line for what needs you',
  discover: 'Discover: the best titles missing from the server, a calendar, and doors to genres, networks and studios',
  title: 'A movie’s page: its ratings, a button to play it, and where it stands on each service',
  activity: 'Activity: a reported problem and a stuck download, each with the button that fixes it',
  stack: 'Stack: every service in a list, with a word on the ones that need a look',
  library: 'The Radarr library: posters, with filters for available and missing movies',
} as const;

export type ShotId = keyof typeof screens | (string & {});

/** What a screen shows, for people who cannot see it. A service's id is its own Overview. */
export function altOf(id: ShotId): string {
  if (id in screens) return `Cupola on a phone. ${screens[id as keyof typeof screens]}.`;
  const s = services().find((x) => x.id === id);
  if (!s) throw new Error(`No screen named ${id}`);
  return `${s.name} in Cupola, on a phone.`;
}

/** A service added since the last captures has no screen yet, and its page shows none. */
export const shotOf = (id: string): ShotId | undefined => (existsSync(inSite(`public/shots/${id}.webp`)) ? id : undefined);

/** The screens the press kit offers as PNG, with their captions. */
export const pressShots = [
  { id: 'home', caption: 'Home' },
  { id: 'discover', caption: 'Discover' },
  { id: 'title', caption: 'A title' },
  { id: 'activity', caption: 'Activity' },
  { id: 'stack', caption: 'Stack' },
  { id: 'truenas', caption: 'TrueNAS' },
] as const;
export const pressMac = [
  { id: 'mac-home', caption: 'Home on a Mac' },
  { id: 'mac-activity', caption: 'Activity on a Mac' },
] as const;
