import { db, fetchAll, type WorldEventRow } from "./db";
import { GENRES } from "./genres";

// Builds the JSON that the app downloads (`WorldEventStockFile` in Models.swift).
// Only events with status = 'published' are included.

export const STOCK_FILE_NAME = "MyHistory-WorldEventStock.json";
export const STOCK_RELEASE_TAG = "world-event-stock";

export async function buildStockJson(): Promise<{ json: string; count: number }> {
  const rows = await fetchAll<WorldEventRow>((from, to) =>
    db()
      .from("world_events")
      .select("*")
      .eq("status", "published")
      .order("year", { ascending: true })
      .order("month", { ascending: true, nullsFirst: true })
      .order("day", { ascending: true, nullsFirst: true })
      .order("id", { ascending: true })
      .range(from, to),
  );

  const file = {
    schemaVersion: 1,
    generatedAt: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
    genres: GENRES.map(({ key, name, colorHex }) => ({ key, name, colorHex })),
    events: rows.map((row) => ({
      id: row.id,
      year: row.year,
      ...(row.month ? { month: row.month } : {}),
      ...(row.month && row.day ? { day: row.day } : {}),
      scope: row.scope,
      genres: row.genres,
      title: row.title,
      summary: row.summary,
      sourceUrls: row.source_urls,
      ...(row.image_url ? { imageUrl: row.image_url } : {}),
      ...(row.image_url && row.image_source_url ? { imageSourceUrl: row.image_source_url } : {}),
      tags: {
        people: row.people,
        regions: row.regions,
        countries: row.countries,
        cities: row.cities,
        keywords: row.keywords,
      },
    })),
  };
  return { json: JSON.stringify(file), count: rows.length };
}
