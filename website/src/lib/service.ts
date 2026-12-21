// What every service page says the same way, from the README's row and the
// app's registry, whether the page is shared or written by hand.
import type { Service } from './repo';
import { site } from '../config';

export const escape = (t: string) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

const d = site.downloads;

/** Where Cupola can be downloaded today, in a sentence. */
export const availability = d.apk
  ? 'It is a public TestFlight beta on iPhone, iPad and Mac, and an APK on Android.'
  : d.testflight
    ? 'It is a public TestFlight beta on iPhone, iPad and Mac today; Android comes with the first GitHub release.'
    : 'It is not open to download yet.';

/** How far the service has been tried, in a sentence. */
export const testedLine = (s: Service) =>
  s.note ??
  {
    verified: `Verified end to end: Cupola's screens and actions have run against a real ${s.name}.`,
    partial: `Partly verified: Cupola's screens have read a real ${s.name}, but its actions have not been tried on one yet.`,
    untested: `Tested against recorded answers from ${s.name}'s API, not yet on a running server.`,
  }[s.tested];
