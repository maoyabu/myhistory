import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import type { ScopeKey, StatusKey } from "./genres";

export type WorldEventRow = {
  id: string;
  year: number;
  month: number | null;
  day: number | null;
  scope: ScopeKey;
  genres: string[];
  title: string;
  summary: string;
  source_urls: string[];
  people: string[];
  regions: string[];
  countries: string[];
  cities: string[];
  keywords: string[];
  /** Representative image (https). Undefined until the image columns are added (schema.sql). */
  image_url?: string | null;
  /** Page the image was taken from (credit link). */
  image_source_url?: string | null;
  image_checked_at?: string | null;
  status: StatusKey;
  origin: "ai" | "manual" | "legacy";
  collection_run_id: string | null;
  reviewed_at: string | null;
  created_at: string;
  updated_at: string;
};

export type WorldEventInsert = Omit<
  WorldEventRow,
  "id" | "created_at" | "updated_at" | "reviewed_at" | "collection_run_id"
> & { collection_run_id?: string | null };

export type CollectionRunRow = {
  id: string;
  year: number;
  genre: string;
  scope: ScopeKey;
  trigger: "manual" | "scheduled";
  status: "running" | "succeeded" | "failed";
  model: string | null;
  inserted_count: number;
  skipped_count: number;
  input_tokens: number | null;
  cache_creation_tokens?: number | null;
  cache_read_tokens?: number | null;
  output_tokens: number | null;
  web_search_requests: number | null;
  error: string | null;
  started_at: string;
  finished_at: string | null;
  /** Set for runs made for a 収集指示 (collection_jobs). */
  job_id?: string | null;
};

let client: SupabaseClient | null = null;

/** Server-only Supabase client using the service-role key (bypasses RLS). Never import from client components. */
export function db(): SupabaseClient {
  if (client) return client;
  // Accept the "API URL" with a copied `/rest/v1/` suffix too; the client needs the bare origin.
  const url = process.env.SUPABASE_URL?.trim().replace(/\/rest\/v1\/?$/, "").replace(/\/+$/, "");
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
  if (!url || !key) {
    throw new Error("SUPABASE_URL と SUPABASE_SERVICE_ROLE_KEY を設定してください。");
  }
  client = createClient(url, key, { auth: { persistSession: false } });
  return client;
}

/** Fetches every row of a query, 1000 rows at a time (PostgREST caps a single response). */
export async function fetchAll<T>(
  build: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>,
): Promise<T[]> {
  const pageSize = 1000;
  const rows: T[] = [];
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await build(from, from + pageSize - 1);
    if (error) throw new Error(error.message);
    rows.push(...(data ?? []));
    if (!data || data.length < pageSize) break;
  }
  return rows;
}

/** Normalizes a title for duplicate detection: lowercase, no spaces or punctuation, full-width folded. */
export function normalizeTitle(title: string): string {
  return title
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[\s\p{P}\p{S}]/gu, "");
}

/** True when two titles very likely describe the same event. */
export function isSameTitle(a: string, b: string): boolean {
  const x = normalizeTitle(a);
  const y = normalizeTitle(b);
  if (!x || !y) return false;
  if (x === y) return true;
  const [short, long] = x.length <= y.length ? [x, y] : [y, x];
  return short.length >= 6 && long.includes(short);
}
