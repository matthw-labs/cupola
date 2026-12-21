# get-seekarr.org

The website for Cupola: a static site built with [Astro](https://astro.build), served by Cloudflare Pages.

## Run it

```bash
cd website
npm ci
npm run dev      # http://localhost:4321
npm run check    # types
npm run build    # writes dist/
```

Node 22.23.4 or later (24 recommended). Run the scripts from `website/`: the build reads files from the rest of the repository.

## What it reads from the repository

The site copies none of these, so it cannot drift from the app:

- **The services table** comes from the README's *Supported services* section (`src/lib/repo.ts`). A change of shape there fails the build.
- **The service marks** come from `tool/service_glyphs/svg/`, the **brand mark** from `assets/brand/`.
- **The number of services**, in the copy too, is the README's: its first lines and its tables must agree, or the build fails.
- **The release notes** on `/changelog/` come from `CHANGELOG.md`, from the release in `src/config.ts` back.
- **The version** is `release` in `src/config.ts`.
- **The claim and the promise** are quoted in `src/config.ts`, exactly as the brand book has them.

## Links that change

`src/config.ts` holds every download link. The GitHub release the site offers is `release`, and each asset link is built from it (`cupola-<release>` plus a suffix per platform), so moving to a new release is one line, changed once that release is published. A link left `null` is not offered: its platform reads *Not open yet* and points at GitHub releases, so no button leads nowhere.

## Deploy on Cloudflare Pages

The site is a Cloudflare Pages project that we publish by hand: a push to GitHub does not deploy it. The *Website* workflow checks and builds every change to `website/` on `main`, with Node 24; to publish, a maintainer builds the same tree and uploads it with Wrangler:

```bash
npm ci && npm run check && npm run build
npx wrangler pages deploy dist --project-name <Pages project> --branch main
```

The project serves the custom domain `get-seekarr.org`, with **Web Analytics** turned on: Cloudflare injects its cookieless beacon, which `public/_headers` already allows. Security headers, caching and short redirects (`/download`, `/sonarr`, `/lunasea`, ...) live in `public/_headers` and `public/_redirects`; the project's own `pages.dev` address answers with `noindex`, so search engines keep only the real domain.

## After a deploy

```bash
npm run indexnow
```

It submits every page of the live sitemap to IndexNow (Bing, Yandex, Seznam, Naver and the engines that share with them). The key is public by design: `public/indexnow-key.txt` holds it, and the site serves it so IndexNow can check the site is ours. Google is not part of IndexNow: it reads `sitemap-index.xml` through Search Console.

## How it is doing

```bash
npm run report
```

It reads GitHub (views, referrers, stars, downloads, through `gh`), Cloudflare (visits and AI crawlers), Google Search Console (queries, pages, and each sitemap page's indexing) and Bing Webmaster Tools, read-only, and compares them with the last run. Each run is kept in `~/.local/state/cupola-site-report`, never in the repository. The credentials live in the macOS Keychain under the service `cupola-site-report` (accounts `cloudflare`, `google`, `bing`), and a source without one is skipped:

- **Cloudflare**: a custom API token with Account Analytics Read, Zone Analytics Read and Zone Read on `get-seekarr.org`. `security add-generic-password -U -s cupola-site-report -a cloudflare -w` asks for it.
- **Bing**: the API key from Webmaster Tools, Settings, API Access. Same command with `-a bing`.
- **Google**: a service account (Google Cloud project with the Search Console API on, no roles), added to the Search Console property as a Restricted user. Its JSON key goes in base64: `security add-generic-password -U -s cupola-site-report -a google -w "$(base64 -i key.json)"`, then delete the file.

Google has no API for asking it to index a page: that stays a click in Search Console, and the report says which pages need it.

## Artwork

The posters and stills are Blender open movies under Creative Commons Attribution, credited on `/credits/`. `scripts/build_art.py` bakes them into `public/art/` (WebP), `src/og/` (JPEG for the social cards) and `src/data/light.json` (each title's light); it needs Pillow and a folder of the original images.

The social cards (`/og/<page>.png`) are drawn at build time from `src/og/`, which also holds static instances of Bricolage Grotesque (600, width 80) and Onest (500) cut from `assets/fonts/` with fontTools, since the card renderer reads no variable axes.

## Screens

`public/shots/` holds real screens, captured from the demo home: one per service (its id is the file's name), a few of the app's own, and two of the Mac window. Phones are 390 × 844 at 2x, the Mac 1440 × 900 scaled to 2160 × 1350, both WebP. A service without a file has a page without a phone, so a new integration does not wait for its picture. The press kit's PNGs are drawn from the same files at build time. `Phone.astro` is something else: the interactive model of the home page's tour.

## Words

The copy follows the brand book (`design/system/README.md`, *Who Cupola is* and *Words*): American English, sentence case, no em dash, no selling words, *movie* never *film*, and nothing promised that the app does not do.
