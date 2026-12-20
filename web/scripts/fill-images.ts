// Looks up representative images for events that have not been checked yet (no AI, no API cost).
// Published events first. Runs daily after the collection (GitHub Actions) so existing events
// get images gradually; new events get them right when they are collected.
//
//   npm run fill-images -- [--limit 300] [--recheck]
//     --recheck  also retry events checked before that still have no image

import { parseArgs } from "node:util";
import { db } from "../lib/db";
import { attachImages } from "../lib/images";

const { values } = parseArgs({
  options: {
    limit: { type: "string", default: "300" },
    recheck: { type: "boolean", default: false },
  },
});

async function main() {
  const limit = Math.max(1, Math.min(Number(values.limit) || 300, 5000));
  let query = db().from("world_events").select("id, source_urls, status");
  query = values.recheck ? query.is("image_url", null) : query.is("image_checked_at", null);
  // 'published' > 'hidden' > 'draft' alphabetically: published events first.
  const { data, error } = await query
    .order("status", { ascending: false })
    .order("year", { ascending: false })
    .limit(limit);
  if (error) {
    throw new Error(
      error.message.includes("image_")
        ? "画像の列がありません。SQL Editor で最新の supabase/schema.sql を実行してください。"
        : error.message,
    );
  }
  const events = (data ?? []) as { id: string; source_urls: string[] }[];
  if (events.length === 0) {
    console.log("画像を探す出来事はありません。");
    return;
  }
  const found = await attachImages(events);
  console.log(`${events.length}件を確認し、${found}件に画像を設定しました。`);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
