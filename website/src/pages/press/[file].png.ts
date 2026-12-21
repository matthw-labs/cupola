import type { APIRoute, GetStaticPaths } from 'astro';
import sharp from 'sharp';
import { pressMac, pressShots } from '../../data/shots';
import { inSite } from '../../lib/paths';

// The press kit's screens as PNG, which every editor and newsroom takes. Drawn
// from the site's own files, so the kit always shows what the site shows.
export const getStaticPaths: GetStaticPaths = () =>
  [...pressShots, ...pressMac].map((s) => ({ params: { file: `cupola-${s.id}` }, props: { id: s.id } }));

export const GET: APIRoute = async ({ props }) =>
  new Response(new Uint8Array(await sharp(inSite(`public/shots/${props.id}.webp`)).png().toBuffer()), {
    headers: { 'Content-Type': 'image/png' },
  });
