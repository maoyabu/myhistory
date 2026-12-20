import { db } from "./db";

// Finds a representative image for a world event from its source pages, without the AI
// (plain HTTP, no API cost). The image itself is not copied: only its URL is stored
// (`world_events.image_url`) together with the page it came from (`image_source_url`),
// and the app loads it from there.
//
// Order of preference:
//   1. Wikipedia source → the article's lead image (Wikimedia, freely licensed in most cases)
//   2. Other sources → the page's og:image / twitter:image
// Only https URLs are kept (the app blocks plain http).

const FETCH_TIMEOUT_MS = 8000;
const MAX_HTML_CHARS = 400_000;
/** Generic client name (Wikimedia asks automated clients to identify themselves). */
const USER_AGENT = "MyHistoryWorldEventsBot/1.0 (world event image lookup)";

export type EventImage = { imageUrl: string; sourcePageUrl: string };

/** Images that are site logos / placeholders rather than a picture of the event. */
const GENERIC_IMAGE = /(logo|no[-_]?image|noimage|default|placeholder|blank|favicon|sprite|icon[-_]|ogp?[-_]?common|common[-_/]ogp?)/i;

function httpsUrl(raw: string | undefined | null, base?: string): string | null {
  if (!raw) return null;
  try {
    const url = new URL(raw.trim(), base);
    if (url.protocol === "http:") url.protocol = "https:";
    if (url.protocol !== "https:") return null;
    return url.toString();
  } catch {
    return null;
  }
}

async function fetchWithTimeout(url: string, accept: string): Promise<Response | null> {
  try {
    const response = await fetch(url, {
      headers: { "User-Agent": USER_AGENT, Accept: accept, "Accept-Language": "ja,en;q=0.8" },
      redirect: "follow",
      signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
    });
    return response.ok ? response : null;
  } catch {
    return null;
  }
}

// ---- Wikipedia ----

function wikipediaArticle(raw: string): { lang: string; title: string } | null {
  try {
    const url = new URL(raw);
    const host = url.hostname.match(/^([a-z-]+)\.(?:m\.)?wikipedia\.org$/);
    const path = url.pathname.match(/^\/wiki\/(.+)$/);
    if (!host || !path) return null;
    return { lang: host[1], title: decodeURIComponent(path[1]) };
  } catch {
    return null;
  }
}

async function wikipediaLeadImage(lang: string, title: string): Promise<string | null> {
  const endpoint = `https://${lang}.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(title)}`;
  const response = await fetchWithTimeout(endpoint, "application/json");
  if (!response) return null;
  try {
    const json = (await response.json()) as {
      thumbnail?: { source?: string };
      originalimage?: { source?: string; width?: number };
    };
    const original = json.originalimage;
    // SVG originals cannot be shown by the app; their thumbnails are PNG renders.
    if (original?.source && !/\.svg$/i.test(original.source) && (original.width ?? 0) <= 1600) {
      return httpsUrl(original.source);
    }
    return httpsUrl(json.thumbnail?.source);
  } catch {
    return null;
  }
}

// ---- og:image ----

function decodeEntities(value: string): string {
  return value
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}

function metaContent(html: string, keys: string[]): string | null {
  for (const tag of html.match(/<meta\b[^>]*>/gi) ?? []) {
    const key = tag.match(/\b(?:property|name)\s*=\s*["']([^"']+)["']/i)?.[1]?.toLowerCase();
    if (!key || !keys.includes(key)) continue;
    const content = tag.match(/\bcontent\s*=\s*["']([^"']*)["']/i)?.[1];
    if (content) return decodeEntities(content);
  }
  return null;
}

async function pageOgImage(pageUrl: string): Promise<string | null> {
  const response = await fetchWithTimeout(pageUrl, "text/html,application/xhtml+xml");
  if (!response) return null;
  if (!(response.headers.get("content-type") ?? "").includes("html")) return null;
  let html: string;
  try {
    html = (await response.text()).slice(0, MAX_HTML_CHARS);
  } catch {
    return null;
  }
  const raw = metaContent(html, [
    "og:image:secure_url",
    "og:image:url",
    "og:image",
    "twitter:image",
    "twitter:image:src",
  ]);
  const image = httpsUrl(raw, response.url || pageUrl);
  if (!image || GENERIC_IMAGE.test(new URL(image).pathname)) return null;
  return image;
}

/** Finds an image for an event from its source URLs. Returns null when none is found. */
export async function findEventImage(sourceUrls: string[]): Promise<EventImage | null> {
  // Wikipedia first: lead images are chosen by editors and mostly freely licensed.
  for (const source of sourceUrls) {
    const article = wikipediaArticle(source);
    if (!article) continue;
    const imageUrl = await wikipediaLeadImage(article.lang, article.title);
    if (imageUrl) return { imageUrl, sourcePageUrl: source };
  }
  for (const source of sourceUrls) {
    if (wikipediaArticle(source)) continue;
    const imageUrl = await pageOgImage(source);
    if (imageUrl) return { imageUrl, sourcePageUrl: source };
  }
  return null;
}

/**
 * Looks up and stores images for the given events. `image_checked_at` is set even when no image
 * is found, so the backfill does not retry the same event every day.
 * Never throws: a missing image must not fail a collection run.
 * @returns number of events that got an image.
 */
export async function attachImages(events: { id: string; source_urls: string[] }[]): Promise<number> {
  let found = 0;
  const queue = [...events];
  const worker = async () => {
    for (let event = queue.shift(); event; event = queue.shift()) {
      const image = await findEventImage(event.source_urls).catch(() => null);
      const { error } = await db()
        .from("world_events")
        // When nothing is found, an image set by hand is left as it is.
        .update({
          ...(image ? { image_url: image.imageUrl, image_source_url: image.sourcePageUrl } : {}),
          image_checked_at: new Date().toISOString(),
        })
        .eq("id", event.id);
      if (error) {
        // Most likely the image columns were not added yet (run the latest supabase/schema.sql).
        console.error(`画像の保存に失敗しました (${event.id}): ${error.message}`);
        queue.length = 0;
        return;
      }
      if (image) found++;
    }
  };
  await Promise.all([worker(), worker(), worker(), worker()]);
  return found;
}
