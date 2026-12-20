"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { BudgetExceededError, getBudgetStatus } from "@/lib/budget";
import { collectEvents, describeTarget, type CollectTarget } from "@/lib/collector";
import { db } from "@/lib/db";
import { GENRE_KEYS, isGenreKey, isScopeKey, isStatusKey, SCOPES, type GenreKey, type ScopeKey } from "@/lib/genres";
import { canDispatch, dispatchWorkflow } from "@/lib/github";
import { findEventImage } from "@/lib/images";
import { getJob, getJobProgress, jobTarget, parseJobInput, runningJobIds, updateJob } from "@/lib/jobs";
import { getSettings, isModelKey, saveCreditBalance, saveSettings } from "@/lib/settings";

const COLLECT_WORKFLOW = "collect-world-events.yml";
const PUBLISH_WORKFLOW = "publish-world-events.yml";
/** Max targets run inside the web server (without GitHub Actions). */
const INLINE_COLLECT_LIMIT = 10;

function splitList(raw: FormDataEntryValue | null, separator: RegExp): string[] {
  return String(raw ?? "")
    .split(separator)
    .map((s) => s.trim())
    .filter(Boolean);
}

function optionalInt(raw: FormDataEntryValue | null): number | null {
  const value = String(raw ?? "").trim();
  if (!value) return null;
  const n = Number(value);
  return Number.isInteger(n) ? n : null;
}

function safeReturnTo(raw: FormDataEntryValue | null): string {
  const value = String(raw ?? "/");
  return value.startsWith("/") && !value.startsWith("//") ? value : "/";
}

/** Adds `saved=<id>` to a same-site path so the list can scroll to the saved event. */
function withSavedParam(path: string, id: string | undefined): string {
  if (!id) return path;
  const url = new URL(path, "http://localhost");
  url.searchParams.set("saved", id);
  return `${url.pathname}${url.search}`;
}

// ---- Automatic publishing ----

/** True if any of the given events is currently published. */
async function anyPublished(ids: string[]): Promise<boolean> {
  if (ids.length === 0) return false;
  const { count } = await db()
    .from("world_events")
    .select("id", { count: "exact", head: true })
    .in("id", ids)
    .eq("status", "published");
  return (count ?? 0) > 0;
}

/**
 * Re-publishes the stock to the app when the published content changed. Needs GITHUB_DISPATCH_TOKEN;
 * without it the daily scheduled publish picks the change up. The publish workflow cancels an
 * in-progress run, so rapid successive edits end in one upload of the latest state.
 */
async function autoPublish(): Promise<void> {
  if (!canDispatch()) return;
  try {
    await dispatchWorkflow(PUBLISH_WORKFLOW, {});
  } catch (error) {
    // Editing must not fail because GitHub is unreachable; the daily publish catches up.
    console.error("自動配信の起動に失敗しました:", error);
  }
}

// ---- Event editing ----

export async function saveEvent(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  const year = Number(formData.get("year"));
  const scope = String(formData.get("scope"));
  const status = String(formData.get("status") ?? "draft");
  const genres = formData.getAll("genres").map(String).filter(isGenreKey);
  const title = String(formData.get("title") ?? "").trim();
  const month = optionalInt(formData.get("month"));

  if (!Number.isInteger(year) || !title || !isScopeKey(scope) || !isStatusKey(status) || genres.length === 0) {
    throw new Error("年・タイトル・地域・ジャンル（1つ以上）・状態は必須です。");
  }

  const comma = /[,、\n]/;
  const record = {
    year,
    month,
    day: month ? optionalInt(formData.get("day")) : null,
    scope,
    genres,
    title,
    summary: String(formData.get("summary") ?? "").trim(),
    source_urls: splitList(formData.get("source_urls"), /\s+/),
    people: splitList(formData.get("people"), comma),
    regions: splitList(formData.get("regions"), comma),
    countries: splitList(formData.get("countries"), comma),
    cities: splitList(formData.get("cities"), comma),
    keywords: splitList(formData.get("keywords"), comma),
    status,
    reviewed_at: status === "draft" ? null : new Date().toISOString(),
  };

  const imageUrl = String(formData.get("image_url") ?? "").trim();
  const image = {
    image_url: imageUrl || null,
    image_source_url: imageUrl ? String(formData.get("image_source_url") ?? "").trim() || null : null,
  };
  if (image.image_url && !/^https:\/\//i.test(image.image_url)) {
    throw new Error("画像URLは https:// で始まるURLを入力してください（アプリは http の画像を表示できません）。");
  }

  const wasPublished = id ? await anyPublished([id]) : false;
  const write = (values: Record<string, unknown>) =>
    id
      ? db().from("world_events").update(values).eq("id", id).select("id")
      : db().from("world_events").insert({ ...values, origin: "manual" }).select("id");
  let { data: saved, error } = await write({ ...record, ...image });
  if (error?.message.includes("image_")) {
    // The image columns were added later (schema.sql); still save the rest.
    ({ data: saved, error } = await write(record));
  }
  if (error) throw new Error(error.message);
  if (wasPublished || status === "published") await autoPublish();

  revalidatePath("/");
  // The list scrolls to and highlights the saved event (`saved` parameter).
  const savedId = id || (saved as { id: string }[] | null)?.[0]?.id;
  redirect(withSavedParam(safeReturnTo(formData.get("returnTo")), savedId));
}

/** Looks up the image again from the event's source pages (edit page button). */
export async function refetchEventImage(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  const returnTo = safeReturnTo(formData.get("returnTo"));
  function back(kind: "imageMessage" | "imageError", text: string): never {
    redirect(`/events/${id}?returnTo=${encodeURIComponent(returnTo)}&${kind}=${encodeURIComponent(text)}`);
  }

  const { data, error } = await db().from("world_events").select("source_urls").eq("id", id).maybeSingle<{ source_urls: string[] }>();
  if (error || !data) back("imageError", error?.message ?? "出来事が見つかりません。");
  const image = await findEventImage(data.source_urls);
  if (!image) back("imageError", "ソースのページから画像が見つかりませんでした。画像URLを直接入力できます。");

  const wasPublished = await anyPublished([id]);
  const { error: updateError } = await db()
    .from("world_events")
    .update({
      image_url: image.imageUrl,
      image_source_url: image.sourcePageUrl,
      image_checked_at: new Date().toISOString(),
    })
    .eq("id", id);
  if (updateError) {
    back(
      "imageError",
      updateError.message.includes("image_")
        ? "画像の列がありません。SQL Editor で最新の supabase/schema.sql を実行してください。"
        : updateError.message,
    );
  }
  if (wasPublished) await autoPublish();
  revalidatePath("/");
  back("imageMessage", "ソースのページから画像を取得しました。");
}

export async function deleteEvent(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  const wasPublished = await anyPublished([id]);
  const { error } = await db().from("world_events").delete().eq("id", id);
  if (error) throw new Error(error.message);
  if (wasPublished) await autoPublish();
  revalidatePath("/");
  redirect(safeReturnTo(formData.get("returnTo")));
}

/** Bulk action from the list: status change ("published" / "hidden" / "draft") or "delete". */
export async function bulkAction(formData: FormData) {
  const ids = formData.getAll("ids").map(String).filter(Boolean);
  const action = String(formData.get("bulk") ?? "");
  if (ids.length > 0) {
    const wasPublished = await anyPublished(ids);
    if (action === "delete") {
      const { error } = await db().from("world_events").delete().in("id", ids);
      if (error) throw new Error(error.message);
    } else if (isStatusKey(action)) {
      const { error } = await db()
        .from("world_events")
        .update({ status: action, reviewed_at: action === "draft" ? null : new Date().toISOString() })
        .in("id", ids);
      if (error) throw new Error(error.message);
    }
    if (wasPublished || action === "published") await autoPublish();
  }
  revalidatePath("/");
  redirect(safeReturnTo(formData.get("returnTo")));
}

// ---- AI collection ----

export async function startCollect(formData: FormData) {
  const fromYear = Number(formData.get("fromYear"));
  const toYear = Number(formData.get("toYear") || fromYear);
  const genres = formData.getAll("genres").map(String).filter(isGenreKey) as GenreKey[];
  const scopes = formData.getAll("scopes").map(String).filter(isScopeKey) as ScopeKey[];

  if (!Number.isInteger(fromYear) || !Number.isInteger(toYear) || toYear < fromYear) {
    redirect(`/collect?error=${encodeURIComponent("年の指定が不正です。")}`);
  }
  if (genres.length === 0 || scopes.length === 0) {
    redirect(`/collect?error=${encodeURIComponent("ジャンルと地域を1つ以上選んでください。")}`);
  }

  const targets: CollectTarget[] = [];
  // Newest year first, going back in time.
  for (let year = toYear; year >= fromYear; year--) {
    for (const genre of genres) for (const scope of scopes) targets.push({ year, genre, scope });
  }

  // The monthly budget has priority: refuse up front when it cannot pay for even one run,
  // and tell how many of the requested runs it can pay for. Each run is checked again before it starts.
  const settings = await getSettings();
  const budget = await getBudgetStatus(settings);
  if (budget.affordableRuns < 1) {
    redirect(`/collect?error=${encodeURIComponent("今月の予算の残りでは収集できません。収集設定で予算を見直してください。")}`);
  }
  const budgetNote =
    budget.affordableRuns < targets.length
      ? `\n※ 予算の残りで実行できるのは約${budget.affordableRuns}件です。超える分は実行されません。`
      : "";

  if (canDispatch()) {
    await dispatchWorkflow(COLLECT_WORKFLOW, {
      year: String(fromYear),
      to_year: String(toYear),
      genre: genres.length === GENRE_KEYS.length ? "all" : genres.join(","),
      scope: scopes.length === SCOPES.length ? "all" : scopes[0],
    });
    redirect(`/collect?message=${encodeURIComponent(`GitHub Actions で ${targets.length}件の収集を開始しました。完了まで数分〜数十分かかります。${budgetNote}`)}`);
  }

  if (targets.length > INLINE_COLLECT_LIMIT) {
    redirect(
      `/collect?error=${encodeURIComponent(
        `GitHub Actions 未設定のため、一度に収集できるのは${INLINE_COLLECT_LIMIT}件までです（指定: ${targets.length}件）。`,
      )}`,
    );
  }

  const lines: string[] = [];
  for (const target of targets) {
    try {
      const result = await collectEvents(target, "manual", settings);
      lines.push(`${describeTarget(target)}: 追加${result.inserted}件 / スキップ${result.skipped}件`);
    } catch (error) {
      if (error instanceof BudgetExceededError) {
        lines.push(`${describeTarget(target)} 以降: ${error.message}`);
        break;
      }
      lines.push(`${describeTarget(target)}: 失敗 ${error instanceof Error ? error.message : error}`);
    }
  }
  revalidatePath("/");
  revalidatePath("/collect");
  redirect(`/collect?message=${encodeURIComponent(lines.join("\n"))}`);
}

// ---- Collector settings ----

function intInRange(raw: FormDataEntryValue | null, min: number, max: number, label: string): number {
  const n = Number(String(raw ?? "").trim());
  if (!Number.isInteger(n) || n < min || n > max) throw new Error(`${label}は${min}〜${max}の整数で入力してください。`);
  return n;
}

export async function saveCollectorSettings(formData: FormData) {
  let message: string;
  try {
    const model = String(formData.get("model"));
    if (!isModelKey(model)) throw new Error("モデルを選択してください。");
    const currentYear = new Date().getFullYear();
    const fromYear = intInRange(formData.get("fromYear"), 1800, currentYear, "開始年");
    const toYearRaw = String(formData.get("toYear") ?? "").trim();
    const toYear = toYearRaw ? intInRange(toYearRaw, fromYear, currentYear, "終了年") : null;
    const genres = formData.getAll("genres").map(String).filter(isGenreKey) as GenreKey[];
    const scopes = formData.getAll("scopes").map(String).filter(isScopeKey) as ScopeKey[];
    if (genres.length === 0) throw new Error("ジャンルを1つ以上選んでください。");
    if (scopes.length === 0) throw new Error("地域を1つ以上選んでください。");
    const rate = Number(String(formData.get("usdJpyRate") ?? "").trim());
    if (!(rate > 0)) throw new Error("為替レートを入力してください。");

    await saveSettings({
      model,
      maxEventsPerRun: intInRange(formData.get("maxEventsPerRun"), 1, 20, "1回の最大件数"),
      maxSearches: intInRange(formData.get("maxSearches"), 1, 20, "検索回数"),
      runsPerDay: intInRange(formData.get("runsPerDay"), 0, 100, "1日あたりの回数"),
      monthlyBudgetJpy: intInRange(formData.get("monthlyBudgetJpy"), 0, 10_000_000, "月額予算"),
      usdJpyRate: rate,
      fromYear,
      toYear,
      genres,
      scopes,
      refreshDays: intInRange(formData.get("refreshDays"), 1, 365, "今年分の更新間隔"),
      promptCache: formData.get("promptCache") === "on",
    });
    message = "saved";
  } catch (error) {
    redirect(`/settings?error=${encodeURIComponent(error instanceof Error ? error.message : String(error))}`);
  }
  revalidatePath("/settings");
  revalidatePath("/collect");
  redirect(`/settings?message=${message}`);
}

/** Records the Claude API credit balance read in the Console (blank clears it). */
export async function saveCreditBalanceAction(formData: FormData) {
  try {
    const raw = String(formData.get("creditBalanceUsd") ?? "").trim().replace(/[$,]/g, "");
    const usd = raw === "" ? null : Number(raw);
    if (usd != null && !(Number.isFinite(usd) && usd >= 0)) throw new Error("残高はドルの数値で入力してください。");
    await saveCreditBalance(usd);
  } catch (error) {
    redirect(`/settings?error=${encodeURIComponent(error instanceof Error ? error.message : String(error))}`);
  }
  revalidatePath("/", "layout");
  redirect("/settings?message=credit");
}

// ---- 収集指示 (collection jobs) ----

function jobFormValues(formData: FormData) {
  const text = (key: string) => String(formData.get(key) ?? "");
  return {
    title: text("title"),
    instruction: text("instruction"),
    fromYear: text("fromYear"),
    toYear: text("toYear"),
    scopes: formData.getAll("scopes").map(String),
    genres: formData.getAll("genres").map(String),
    maxEvents: text("maxEvents"),
  };
}

function jobsRedirect(kind: "message" | "error", text: string): never {
  redirect(`/jobs?${kind}=${encodeURIComponent(text)}`);
}

export async function createJob(formData: FormData) {
  let message: string;
  try {
    const input = parseJobInput(jobFormValues(formData));
    const { error } = await db().from("collection_jobs").insert({ ...input, status: "active" });
    if (error) {
      throw new Error(
        error.message.includes("collection_jobs")
          ? "収集指示のテーブルがありません。SQL Editor で最新の supabase/schema.sql を実行してください。"
          : error.message,
      );
    }
    message = `収集指示「${input.title}」を登録しました。毎日の定期収集で、新しい年から順に実行されます。`;
  } catch (error) {
    jobsRedirect("error", error instanceof Error ? error.message : String(error));
  }
  revalidatePath("/jobs");
  jobsRedirect("message", message);
}

export async function saveJobEdit(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  let message: string;
  try {
    const input = parseJobInput(jobFormValues(formData));
    const job = await updateJob(id, input);
    message =
      job.status === "completed"
        ? `収集指示「${job.title}」を更新しました。指定した範囲はすべて収集済みのため「完了」になっています。`
        : `収集指示「${job.title}」を更新しました。収集済みの年はそのままで、残りの年を新しい順に実行します。`;
  } catch (error) {
    jobsRedirect("error", error instanceof Error ? error.message : String(error));
  }
  revalidatePath("/jobs");
  jobsRedirect("message", message);
}

export async function setJobStatus(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  const status = String(formData.get("status") ?? "");
  if (status !== "active" && status !== "paused") jobsRedirect("error", "不正な操作です。");
  const { error } = await db()
    .from("collection_jobs")
    .update({ status, updated_at: new Date().toISOString() })
    .eq("id", id)
    .neq("status", "completed");
  if (error) jobsRedirect("error", error.message);
  revalidatePath("/jobs");
  jobsRedirect("message", status === "paused" ? "一時停止しました。" : "再開しました。");
}

export async function deleteJob(formData: FormData) {
  const id = String(formData.get("id") ?? "");
  // Collected events stay; their runs keep the history (job_id is set to null).
  const { error } = await db().from("collection_jobs").delete().eq("id", id);
  if (error) jobsRedirect("error", error.message);
  revalidatePath("/jobs");
  jobsRedirect("message", "収集指示を削除しました（集めた出来事は残っています）。");
}

/** Runs the next unit of a job now, inside the web server (to try an instruction before waiting a day). */
export async function runJobOnce(formData: FormData) {
  const job = await getJob(String(formData.get("id") ?? ""));
  if (!job) jobsRedirect("error", "収集指示が見つかりません。");
  // Never run the same job twice at once (a manual run, or the scheduled run on GitHub Actions).
  if ((await runningJobIds([job.id])).has(job.id)) {
    jobsRedirect("error", `収集指示「${job.title}」は今収集中です。終わってからもう一度押してください。`);
  }
  const next = (await getJobProgress([job])).get(job.id)?.remaining[0];
  if (!next) jobsRedirect("message", "この収集指示はすべて完了しています。");
  const target = jobTarget(job, next.year, next.scope);
  let message: string;
  try {
    const result = await collectEvents(target, "manual");
    message = `${describeTarget(target)}: 追加 ${result.inserted}件 / スキップ ${result.skipped}件`;
    if (result.skippedReasons.length) message += `\n${result.skippedReasons.map((r) => `- ${r}`).join("\n")}`;
  } catch (error) {
    jobsRedirect("error", `${describeTarget(target)}: ${error instanceof Error ? error.message : String(error)}`);
  }
  revalidatePath("/jobs");
  revalidatePath("/");
  jobsRedirect("message", message);
}

// ---- Publishing ----

export async function startPublish() {
  if (!canDispatch()) {
    redirect(`/publish?error=${encodeURIComponent("GITHUB_DISPATCH_TOKEN が未設定です。GitHub の Actions タブから「Publish world events」を手動実行してください。")}`);
  }
  await dispatchWorkflow(PUBLISH_WORKFLOW, {});
  redirect(`/publish?message=${encodeURIComponent("配信を開始しました。1〜2分でアプリから取得できるようになります。")}`);
}
