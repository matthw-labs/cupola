// The release notes, read from the repository's CHANGELOG.md rather than
// copied: one entry per `## <version>`, from the release the site offers back
// to 1.0. A newer entry (the next version, still being written) is left out
// until its release is the one in config.ts. The notes use a small part of
// Markdown (### headings, one level of bullets, paragraphs, bold, code, links,
// #issue), and a shape this reader does not know fails the build.
import { readFileSync } from 'node:fs';
import { site } from '../config';
import { inRepo } from './paths';
import { escape } from './service';

export interface Release {
  version: string;
  /** What the release is, in the changelog's own opening paragraph, as HTML. */
  intro: string;
  sections: { title: string; html: string }[];
}

const inline = (md: string) =>
  escape(md)
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
    .replace(/(^|[^*])\*([^*]+)\*/g, '$1<em>$2</em>')
    .replace(/\[([^\]]+)\]\((https:\/\/[^)\s]+)\)/g, '<a href="$2" rel="noopener">$1</a>')
    .replace(/(^|[\s(])#(\d+)\b/g, `$1<a href="${site.issues}/$2" rel="noopener">#$2</a>`);

function blocks(lines: string[]): string {
  const out: string[] = [];
  for (const block of lines.join('\n').split(/\n(?=- )|\n\s*\n/)) {
    if (!block.trim()) continue;
    const text = block.replace(/\s*\n\s*/g, ' ').trim();
    if (/^(#|>|\||\d+\. |```)/.test(text)) throw new Error(`CHANGELOG.md: a shape this reader does not know: ${text.slice(0, 60)}`);
    if (text.startsWith('- ')) {
      const li = `<li>${inline(text.slice(2))}</li>`;
      if (out.at(-1)?.endsWith('</ul>')) out[out.length - 1] = out.at(-1)!.replace(/<\/ul>$/, `${li}</ul>`);
      else out.push(`<ul>${li}</ul>`);
    } else out.push(`<p>${inline(text)}</p>`);
  }
  return out.join('');
}

export function releases(): Release[] {
  const all = readFileSync(inRepo('CHANGELOG.md'), 'utf8')
    .split(/^## /m)
    .slice(1)
    .map((entry) => {
      const [version, ...rest] = entry.split('\n');
      const [intro, ...sections] = rest.join('\n').split(/^### /m);
      return {
        version: version.trim(),
        intro: blocks(intro.split('\n')),
        // How to install is /install/'s to say, for the release of today.
        sections: sections
          .map((s) => s.split('\n'))
          .filter(([title]) => title.trim() !== 'Install')
          .map(([title, ...body]) => ({ title: title.trim(), html: blocks(body) })),
      };
    });
  const from = all.findIndex((r) => r.version === site.release);
  if (from < 0) throw new Error(`CHANGELOG.md: no entry for ${site.release}, the release in src/config.ts`);
  return all.slice(from);
}
