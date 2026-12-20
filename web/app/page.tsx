import Link from "next/link";
import { bulkAction } from "./actions";
import { ScrollToSaved } from "./ScrollToSaved";
import { db, type WorldEventRow } from "@/lib/db";
import { GENRES, genreName, isGenreKey, isScopeKey, isStatusKey, SCOPES, scopeName, STATUSES } from "@/lib/genres";

export const dynamic = "force-dynamic";

const PAGE_SIZE = 100;

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

function param(params: Record<string, string | string[] | undefined>, key: string): string {
  const value = params[key];
  return (Array.isArray(value) ? value[0] : value) ?? "";
}

export default async function EventListPage({ searchParams }: { searchParams: SearchParams }) {
  const params = await searchParams;
  const year = param(params, "year");
  const genre = param(params, "genre");
  const scope = param(params, "scope");
  const status = param(params, "status") || "draft";
  const q = param(params, "q").replace(/[,()%*\\]/g, " ").trim();
  const page = Math.max(1, Number(param(params, "page")) || 1);
  /** Event just saved on the edit page: scrolled to and highlighted. */
  const savedId = param(params, "saved");

  let query = db().from("world_events").select("*", { count: "exact" });
  if (/^\d{4}$/.test(year)) query = query.eq("year", Number(year));
  if (isGenreKey(genre)) query = query.contains("genres", [genre]);
  if (isScopeKey(scope)) query = query.eq("scope", scope);
  if (isStatusKey(status)) query = query.eq("status", status);
  if (q) query = query.or(`title.ilike.%${q}%,summary.ilike.%${q}%`);
  const { data, count, error } = await query
    .order("year", { ascending: false })
    .order("month", { ascending: false, nullsFirst: false })
    .order("day", { ascending: false, nullsFirst: false })
    .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE - 1);
  const events = (data ?? []) as WorldEventRow[];

  const statusCounts = await Promise.all(
    STATUSES.map(async (s) => {
      const { count } = await db().from("world_events").select("id", { count: "exact", head: true }).eq("status", s.key);
      return { ...s, count: count ?? 0 };
    }),
  );

  const currentQuery = new URLSearchParams(
    Object.entries({ year, genre, scope, status, q, page: page > 1 ? String(page) : "" }).filter(([, v]) => v),
  ).toString();
  const returnTo = `/${currentQuery ? `?${currentQuery}` : ""}`;
  const pageLink = (p: number) => {
    const sp = new URLSearchParams(currentQuery);
    sp.set("page", String(p));
    return `/?${sp.toString()}`;
  };
  const totalPages = Math.max(1, Math.ceil((count ?? 0) / PAGE_SIZE));

  return (
    <>
      <h1>出来事一覧</h1>

      <div className="stats">
        {statusCounts.map((s) => (
          <Link key={s.key} href={`/?status=${s.key}`}>
            <span className={`badge status-${s.key}`}>{s.name}</span> {s.count}件
          </Link>
        ))}
      </div>

      <form className="card row" method="get">
        <label className="field">
          <span>年</span>
          <input type="number" name="year" defaultValue={year} placeholder="例: 1985" style={{ width: 100 }} />
        </label>
        <label className="field">
          <span>ジャンル</span>
          <select name="genre" defaultValue={genre}>
            <option value="">すべて</option>
            {GENRES.map((g) => (
              <option key={g.key} value={g.key}>{g.name}</option>
            ))}
          </select>
        </label>
        <label className="field">
          <span>地域</span>
          <select name="scope" defaultValue={scope}>
            <option value="">すべて</option>
            {SCOPES.map((s) => (
              <option key={s.key} value={s.key}>{s.name}</option>
            ))}
          </select>
        </label>
        <label className="field">
          <span>状態</span>
          <select name="status" defaultValue={status}>
            {STATUSES.map((s) => (
              <option key={s.key} value={s.key}>{s.name}</option>
            ))}
          </select>
        </label>
        <label className="field grow">
          <span>キーワード</span>
          <input type="search" name="q" defaultValue={q} placeholder="タイトル・要約" />
        </label>
        <button type="submit" className="primary">絞り込み</button>
      </form>

      {error && <div className="notice error">{error.message}</div>}

      {savedId &&
        (events.some((e) => e.id === savedId) ? (
          <ScrollToSaved id={savedId} />
        ) : (
          <div className="notice">
            保存しました。この出来事は今の絞り込み条件（状態・年など）に当てはまらないため、この一覧には表示されていません。{" "}
            <Link href={`/events/${savedId}?returnTo=${encodeURIComponent(returnTo)}`}>保存した出来事を開く</Link>
          </div>
        ))}

      <form action={bulkAction}>
        <input type="hidden" name="returnTo" value={returnTo} />
        <div className="sticky-actions">
          <span className="muted">{count ?? 0}件中 チェックした出来事を:</span>
          <button type="submit" name="bulk" value="published" className="ok">公開</button>
          <button type="submit" name="bulk" value="hidden">非公開</button>
          <button type="submit" name="bulk" value="draft">下書きに戻す</button>
          <button type="submit" name="bulk" value="delete" className="danger">削除</button>
        </div>

        <table>
          <thead>
            <tr>
              <th style={{ width: 28 }}></th>
              <th style={{ width: 110 }}>年月日</th>
              <th style={{ width: 112 }}>写真</th>
              <th>出来事</th>
              <th style={{ width: 200 }}>タグ</th>
              <th style={{ width: 90 }}>状態</th>
            </tr>
          </thead>
          <tbody>
            {events.map((event) => (
              <tr key={event.id} id={`event-${event.id}`} className={event.id === savedId ? "saved-row" : undefined}>
                <td>
                  <input type="checkbox" name="ids" value={event.id} aria-label={event.title} />
                </td>
                <td>
                  {event.year}年{event.month ? `${event.month}月` : ""}
                  {event.month && event.day ? `${event.day}日` : ""}
                  <div>
                    <span className="badge outline">{scopeName(event.scope)}</span>
                  </div>
                </td>
                <td>
                  <EventThumbnail event={event} />
                </td>
                <td className="summary">
                  <div>
                    {event.genres.map((g) => (
                      <span
                        key={g}
                        className="badge"
                        style={{ background: GENRES.find((x) => x.key === g)?.colorHex ?? "#888" }}
                      >
                        {genreName(g)}
                      </span>
                    ))}
                  </div>
                  <Link href={`/events/${event.id}?returnTo=${encodeURIComponent(returnTo)}`}>
                    <strong>{event.title}</strong>
                  </Link>
                  <div>{event.summary}</div>
                  <div className="tags">
                    {event.source_urls.map((url) => (
                      <a key={url} href={url} target="_blank" rel="noreferrer" style={{ marginRight: 8 }}>
                        {safeHost(url)}
                      </a>
                    ))}
                  </div>
                </td>
                <td className="tags">
                  {[...event.people, ...event.countries, ...event.cities, ...event.regions, ...event.keywords]
                    .map((t) => `#${t}`)
                    .join(" ")}
                </td>
                <td>
                  <span className={`badge status-${event.status}`}>
                    {STATUSES.find((s) => s.key === event.status)?.name}
                  </span>
                  {event.origin !== "ai" && (
                    <div className="muted">{event.origin === "manual" ? "手動" : "旧データ"}</div>
                  )}
                </td>
              </tr>
            ))}
            {events.length === 0 && (
              <tr>
                <td colSpan={6} className="muted">該当する出来事はありません。</td>
              </tr>
            )}
          </tbody>
        </table>
      </form>

      <div className="pager">
        {page > 1 && <Link href={pageLink(page - 1)}>← 前へ</Link>}
        <span className="muted">{page} / {totalPages}</span>
        {page < totalPages && <Link href={pageLink(page + 1)}>次へ →</Link>}
      </div>
    </>
  );
}

/** Image preview (URL only; loaded straight from the source site). Click opens the full image. */
function EventThumbnail({ event }: { event: WorldEventRow }) {
  if (!event.image_url) {
    return (
      <div className="thumb thumb-empty muted">
        {event.image_checked_at ? "画像なし" : "未取得"}
      </div>
    );
  }
  return (
    <a href={event.image_url} target="_blank" rel="noreferrer" title={event.image_source_url ?? event.image_url}>
      {/* eslint-disable-next-line @next/next/no-img-element -- external URL preview */}
      <img className="thumb" src={event.image_url} alt="" loading="lazy" referrerPolicy="no-referrer" />
    </a>
  );
}

function safeHost(url: string): string {
  try {
    return new URL(url).host;
  } catch {
    return url;
  }
}
