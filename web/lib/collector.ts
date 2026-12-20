import Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { assertBudgetForRun } from "./budget";
import { db, fetchAll, isSameTitle, type CollectionRunRow, type WorldEventInsert } from "./db";
import { GENRES, GENRE_KEYS, genreName, scopeName, type GenreKey, type ScopeKey } from "./genres";
import { attachImages } from "./images";
import { completeJobIfDone } from "./jobs";
import { getSettings, type CollectorSettings } from "./settings";

// Collects world events for one (year, genre, scope) target with Claude + web search and
// stores them as drafts. Shared by the admin UI (manual run) and scripts/collect.ts (cron).

// Model, events per run and search count come from the 収集設定 page (`collector_settings`).
const EFFORT = (process.env.COLLECTOR_EFFORT ?? "medium") as "low" | "medium" | "high" | "xhigh" | "max";
/** Upper bound on API round trips (pause_turn resumes + one reminder). */
const MAX_TURNS = 6;

export type CollectTarget = {
  year: number;
  /** Main genre (for a 収集指示: the job's first genre). */
  genre: GenreKey;
  scope: ScopeKey;
  /** Set when the run is part of a 収集指示 (collection_jobs): the instruction replaces the genre. */
  job?: {
    id: string;
    title: string;
    instruction: string;
    genres: GenreKey[];
    maxEvents: number;
  };
};

export type CollectResult = {
  runId: string;
  inserted: number;
  skipped: number;
  skippedReasons: string[];
};

// ---- Output schema (submit_events tool) ----

const tagArray = z.array(z.string());

const EventSchema = z.object({
  title: z.string().min(1),
  year: z.number().int(),
  month: z.number().int().min(1).max(12).nullable(),
  day: z.number().int().min(1).max(31).nullable(),
  genres: z.array(z.string()),
  summary: z.string(),
  source_urls: z.array(z.string()),
  people: tagArray,
  regions: tagArray,
  countries: tagArray,
  cities: tagArray,
  keywords: tagArray,
});

const SubmitSchema = z.object({ events: z.array(EventSchema) });

type SubmittedEvent = z.infer<typeof EventSchema>;

const stringArray = { type: "array", items: { type: "string" } } as const;

const SUBMIT_TOOL = {
  name: "submit_events",
  description:
    "調査した出来事を提出する。調査が終わったら必ず1回だけ呼び出す。該当する出来事が見つからなければ events を空配列にする。",
  strict: true,
  input_schema: {
    type: "object",
    additionalProperties: false,
    required: ["events"],
    properties: {
      events: {
        type: "array",
        items: {
          type: "object",
          additionalProperties: false,
          required: [
            "title", "year", "month", "day", "genres", "summary", "source_urls",
            "people", "regions", "countries", "cities", "keywords",
          ],
          properties: {
            title: { type: "string", description: "出来事のタイトル（日本語・30字以内）" },
            year: { type: "integer", description: "出来事が起きた年（西暦）" },
            month: { type: ["integer", "null"], description: "月（確認できた場合のみ。不明なら null）" },
            day: { type: ["integer", "null"], description: "日（確認できた場合のみ。不明なら null）" },
            genres: {
              type: "array",
              items: { type: "string", enum: GENRE_KEYS },
              description: "ジャンルキー。調査対象のジャンルを先頭にし、関連する他ジャンルがあれば追加",
            },
            summary: { type: "string", description: "出来事の要約（日本語・100〜200字・事実のみ）" },
            source_urls: { ...stringArray, description: "根拠となるページのURL。検索で実際に見つけたURLのみ" },
            people: { ...stringArray, description: "関係した人名（フルネーム）" },
            regions: { ...stringArray, description: "関係した地域（例: 東アジア、中東、関東地方）" },
            countries: { ...stringArray, description: "関係した国名" },
            cities: { ...stringArray, description: "関係した都市名" },
            keywords: { ...stringArray, description: "検索用キーワード（3〜6個）" },
          },
        },
      },
    },
  },
} as const;

function systemPrompt(): string {
  const genreList = GENRES.map((g) => `- ${g.key}: ${g.name}（${g.hint}）`).join("\n");
  return `あなたは年表アプリ「じぶん年表」のために、各年の「世の中の出来事」を調べるリサーチャーです。
ユーザーは自分の人生の年表に、その年の世の中の動きを重ねて振り返ります。「あの年にこんなことがあった」と懐かしみ、人に話したくなるような、その年を代表する出来事を選んでください。

調査の進め方:
- web_search で調べ、事実を必ず確認してください。記憶だけで書かないでください。
- 信頼できる情報源（公的機関、主要報道機関、百科事典、公式サイト）を優先してください。
- 出来事は指定された年に実際に起きたもの（発売・公開・開業などはその日付が指定年）に限ります。
- 重要度の高い順に並べてください。数を埋めるために小さな出来事を入れる必要はありません。
- 「調査の指示」が与えられた場合は、ジャンルの代わりにその指示に従って対象を選んでください（例: ヒットチャートの上位曲なら、その年のチャートを調べ、1曲を1件の出来事として順位の高い順に）。
- 「既に登録済みの出来事」と同じ出来事は提出しないでください。

各項目の書き方:
- title: 日本語で30字以内。何が起きたか一目でわかるように。
- summary: 日本語で100〜200字。事実のみを中立的に。推測や評価は書かない。
- month / day: 情報源で確認できた場合のみ。不明なら null。
- genres: 次のキーから選ぶ。調査対象のジャンルを先頭に。
${genreList}
- source_urls: 根拠にしたページのURL（検索結果に実際に出てきたもの）を1〜3件。
- people / regions / countries / cities / keywords: 出来事に関係するものを抽出。該当なしは空配列。

調査が終わったら、submit_events ツールを1回だけ呼び出して結果を提出してください。`;
}

function userPrompt(target: CollectTarget, existingTitles: string[], maxEvents: number): string {
  const genre = GENRES.find((g) => g.key === target.genre)!;
  const subject = target.job
    ? `- 調査の指示: ${target.job.instruction}
- ジャンル（genres の先頭に入れる）: ${target.job.genres.map((key) => GENRES.find((g) => g.key === key)?.name ?? key).join("、")}`
    : `- ジャンル: ${genre.name}（${genre.hint}）`;
  const scopeText =
    target.scope === "domestic"
      ? "国内（日本国内で起きた出来事、または日本で大きな話題になった日本の出来事）"
      : "海外（日本以外の国・地域で起きた出来事）";
  const existing = existingTitles.length
    ? existingTitles.map((t) => `- ${t}`).join("\n")
    : "（なし）";
  return `調査対象:
- 年: ${target.year}年
- 地域: ${scopeText}
${subject}
- 件数: 最大${maxEvents}件

既に登録済みの出来事（${target.year}年・${scopeName(target.scope)}）:
${existing}`;
}

// ---- Helpers ----

function normalizeUrl(raw: string): string | null {
  try {
    const url = new URL(raw);
    if (url.protocol !== "http:" && url.protocol !== "https:") return null;
    url.hash = "";
    return url.toString().replace(/\/$/, "");
  } catch {
    return null;
  }
}

/** URLs that actually appeared in web search / fetch results. Used to drop invented sources. */
function collectSeenUrls(content: Anthropic.Beta.Messages.BetaContentBlock[], into: Set<string>) {
  for (const block of content) {
    const b = block as unknown as { type: string; content?: unknown };
    if (b.type === "web_search_tool_result" && Array.isArray(b.content)) {
      for (const r of b.content as { url?: string }[]) {
        const url = r.url && normalizeUrl(r.url);
        if (url) into.add(url);
      }
    } else if (b.type === "web_fetch_tool_result" && b.content && typeof b.content === "object") {
      const raw = (b.content as { url?: string }).url;
      const url = raw && normalizeUrl(raw);
      if (url) into.add(url);
    }
  }
}

function cleanTags(values: string[]): string[] {
  return [...new Set(values.map((v) => v.trim()).filter(Boolean))].slice(0, 12);
}

// ---- Main ----

export async function collectEvents(
  target: CollectTarget,
  trigger: "manual" | "scheduled",
  settingsOverride?: CollectorSettings,
): Promise<CollectResult> {
  const supabase = db();
  const settings = settingsOverride ?? (await getSettings());
  // The monthly budget has priority: never start a run that would exceed it.
  await assertBudgetForRun(settings);
  const usage = newUsage();

  const { data: run, error: runError } = await supabase
    .from("collection_runs")
    .insert({
      year: target.year,
      genre: target.genre,
      scope: target.scope,
      trigger,
      model: settings.model,
      ...(target.job ? { job_id: target.job.id } : {}),
    })
    .select()
    .single<CollectionRunRow>();
  if (runError || !run) throw new Error(`collection_runs insert failed: ${runError?.message}`);

  try {
    const existing = await fetchAll<{ title: string }>((from, to) =>
      supabase
        .from("world_events")
        .select("title")
        .eq("year", target.year)
        .eq("scope", target.scope)
        .range(from, to),
    );
    const existingTitles = existing.map((e) => e.title);

    const maxEvents = target.job?.maxEvents ?? settings.maxEventsPerRun;
    const events = await askClaude(target, existingTitles, settings, maxEvents, usage);

    const skippedReasons: string[] = [];
    const accepted: WorldEventInsert[] = [];
    const knownTitles = [...existingTitles];

    for (const event of events.slice(0, maxEvents)) {
      const reason = rejectReason(event, target, knownTitles, usage.seenUrls);
      if (reason) {
        skippedReasons.push(`${event.title}: ${reason}`);
        continue;
      }
      const sources = event.source_urls
        .map(normalizeUrl)
        .filter((u): u is string => !!u && usage.seenUrls.has(u));
      const genres = [
        ...new Set([
          ...(target.job?.genres ?? [target.genre]),
          ...event.genres.filter((g) => (GENRE_KEYS as string[]).includes(g)),
        ]),
      ];
      accepted.push({
        year: target.year,
        month: event.month,
        day: event.month ? event.day : null,
        scope: target.scope,
        genres,
        title: event.title.trim(),
        summary: event.summary.trim(),
        source_urls: sources.slice(0, 3),
        people: cleanTags(event.people),
        regions: cleanTags(event.regions),
        countries: cleanTags(event.countries),
        cities: cleanTags(event.cities),
        keywords: cleanTags(event.keywords),
        status: "draft",
        origin: "ai",
        collection_run_id: run.id,
      });
      knownTitles.push(event.title);
    }

    if (accepted.length > 0) {
      const { data: inserted, error } = await supabase
        .from("world_events")
        .insert(accepted)
        .select("id, source_urls");
      if (error) throw new Error(`world_events insert failed: ${error.message}`);
      // Representative images from the source pages (plain HTTP, no API cost; never throws).
      await attachImages((inserted ?? []) as { id: string; source_urls: string[] }[]);
    }

    const result = {
      status: "succeeded",
      inserted_count: accepted.length,
      skipped_count: skippedReasons.length,
      input_tokens: usage.inputTokens,
      output_tokens: usage.outputTokens,
      web_search_requests: usage.webSearchRequests,
      error: skippedReasons.length ? skippedReasons.join("\n").slice(0, 4000) : null,
      finished_at: new Date().toISOString(),
    };
    const { error: updateError } = await supabase
      .from("collection_runs")
      .update({
        ...result,
        cache_creation_tokens: usage.cacheCreationTokens,
        cache_read_tokens: usage.cacheReadTokens,
      })
      .eq("id", run.id);
    if (updateError) {
      // The cache columns were added later (schema.sql); still record the run without them.
      await supabase.from("collection_runs").update(result).eq("id", run.id);
    }
    if (target.job) await completeJobIfDone(target.job.id);

    return { runId: run.id, inserted: accepted.length, skipped: skippedReasons.length, skippedReasons };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    const failed = {
      status: "failed",
      error: message.slice(0, 4000),
      finished_at: new Date().toISOString(),
      // Failed runs are billed too; record what was used so the budget stays accurate.
      input_tokens: usage.inputTokens,
      output_tokens: usage.outputTokens,
      web_search_requests: usage.webSearchRequests,
    };
    const { error: updateError } = await supabase
      .from("collection_runs")
      .update({
        ...failed,
        cache_creation_tokens: usage.cacheCreationTokens,
        cache_read_tokens: usage.cacheReadTokens,
      })
      .eq("id", run.id);
    if (updateError) {
      await supabase.from("collection_runs").update(failed).eq("id", run.id);
    }
    throw error;
  }
}

function rejectReason(
  event: SubmittedEvent,
  target: CollectTarget,
  knownTitles: string[],
  seenUrls: Set<string>,
): string | null {
  if (event.year !== target.year) return `年が対象外 (${event.year})`;
  if (!event.title.trim()) return "タイトルなし";
  if (knownTitles.some((t) => isSameTitle(t, event.title))) return "登録済みと重複";
  const verified = event.source_urls.map(normalizeUrl).filter((u) => u && seenUrls.has(u));
  if (verified.length === 0) return "検索結果で確認できるソースURLがない";
  return null;
}

type Usage = {
  /** Uncached input tokens. */
  inputTokens: number;
  cacheCreationTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  webSearchRequests: number;
  seenUrls: Set<string>;
};

function newUsage(): Usage {
  return {
    inputTokens: 0,
    cacheCreationTokens: 0,
    cacheReadTokens: 0,
    outputTokens: 0,
    webSearchRequests: 0,
    seenUrls: new Set(),
  };
}

/** Runs the research loop. Token usage is accumulated into `usage` even when this throws. */
async function askClaude(
  target: CollectTarget,
  existingTitles: string[],
  settings: CollectorSettings,
  maxEvents: number,
  usage: Usage,
): Promise<SubmittedEvent[]> {
  const client = new Anthropic();

  const webSearch: Anthropic.Beta.Messages.BetaToolUnion = {
    type: "web_search_20260209",
    name: "web_search",
    max_uses: settings.maxSearches,
    ...(target.scope === "domestic"
      ? { user_location: { type: "approximate" as const, country: "JP", timezone: "Asia/Tokyo" } }
      : {}),
  };
  const tools: Anthropic.Beta.Messages.BetaToolUnion[] = [
    webSearch,
    { type: "web_fetch_20260209", name: "web_fetch", max_uses: 4 },
    SUBMIT_TOOL as unknown as Anthropic.Beta.Messages.BetaToolUnion,
  ];

  const messages: Anthropic.Beta.Messages.BetaMessageParam[] = [
    { role: "user", content: userPrompt(target, existingTitles, maxEvents) },
  ];
  let reminded = false;

  for (let turn = 0; turn < MAX_TURNS; turn++) {
    const response = await client.beta.messages.create({
      model: settings.model,
      max_tokens: 16000,
      system: systemPrompt(),
      tools,
      tool_choice: { type: "auto" },
      output_config: { effort: EFFORT },
      // Re-run on a fallback model if the primary model declines (server-side).
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      // Automatic prompt caching (収集設定 で ON/OFF). The web search loop re-reads earlier search
      // results on every step; with caching on, the server also caches after each tool result, so
      // those re-reads bill at the cache-read rate instead of the full input rate.
      ...(settings.promptCache ? { cache_control: { type: "ephemeral" as const } } : {}),
      messages,
    });

    usage.inputTokens += response.usage.input_tokens;
    usage.cacheCreationTokens += response.usage.cache_creation_input_tokens ?? 0;
    usage.cacheReadTokens += response.usage.cache_read_input_tokens ?? 0;
    usage.outputTokens += response.usage.output_tokens;
    usage.webSearchRequests += response.usage.server_tool_use?.web_search_requests ?? 0;
    collectSeenUrls(response.content, usage.seenUrls);

    if (response.stop_reason === "refusal") {
      throw new Error(`モデルが回答を拒否しました: ${response.stop_details?.explanation ?? ""}`);
    }

    const submit = response.content.find(
      (b): b is Anthropic.Beta.Messages.BetaToolUseBlock => b.type === "tool_use" && b.name === "submit_events",
    );
    if (submit) {
      const parsed = SubmitSchema.safeParse(submit.input);
      if (!parsed.success) throw new Error(`submit_events の形式が不正です: ${parsed.error.message}`);
      return parsed.data.events;
    }

    messages.push({ role: "assistant", content: response.content });

    if (response.stop_reason === "pause_turn") {
      // A long server-side search loop paused; re-send so the server resumes it.
      continue;
    }
    if (response.stop_reason === "max_tokens") {
      throw new Error("出力が max_tokens に達しました。");
    }
    if (reminded) break;
    // Ended without submitting: ask once more.
    reminded = true;
    messages.push({ role: "user", content: "調査結果を submit_events ツールで提出してください。" });
  }
  throw new Error("submit_events が呼び出されませんでした。");
}

export function describeTarget(t: CollectTarget): string {
  return `${t.year}年 ${scopeName(t.scope)} ${t.job ? `指示「${t.job.title}」` : genreName(t.genre)}`;
}
