import { deleteEvent, refetchEventImage, saveEvent } from "../actions";
import { DeleteEventButton } from "./DeleteEventButton";
import type { WorldEventRow } from "@/lib/db";
import { GENRES, SCOPES, STATUSES } from "@/lib/genres";

/** Create / edit form for one event. Server component: submits to server actions. */
export function EventForm({
  event,
  returnTo,
  imageMessage,
  imageError,
}: {
  event?: WorldEventRow;
  returnTo: string;
  imageMessage?: string;
  imageError?: string;
}) {
  const join = (values?: string[]) => (values ?? []).join(", ");

  return (
    <>
      <form action={saveEvent} className="card">
        <input type="hidden" name="id" value={event?.id ?? ""} />
        <input type="hidden" name="returnTo" value={returnTo} />

        <div className="row">
          <label className="field grow">
            <span>出来事のタイトル</span>
            <input type="text" name="title" required defaultValue={event?.title} />
          </label>
        </div>

        <div className="row" style={{ marginTop: 12 }}>
          <label className="field">
            <span>年</span>
            <input type="number" name="year" required min={1800} max={2100} defaultValue={event?.year} style={{ width: 100 }} />
          </label>
          <label className="field">
            <span>月（任意）</span>
            <input type="number" name="month" min={1} max={12} defaultValue={event?.month ?? ""} style={{ width: 70 }} />
          </label>
          <label className="field">
            <span>日（任意）</span>
            <input type="number" name="day" min={1} max={31} defaultValue={event?.day ?? ""} style={{ width: 70 }} />
          </label>
          <label className="field">
            <span>地域</span>
            <select name="scope" defaultValue={event?.scope ?? "domestic"}>
              {SCOPES.map((s) => (
                <option key={s.key} value={s.key}>{s.name}</option>
              ))}
            </select>
          </label>
          <label className="field">
            <span>状態</span>
            <select name="status" defaultValue={event?.status ?? "draft"}>
              {STATUSES.map((s) => (
                <option key={s.key} value={s.key}>{s.name}</option>
              ))}
            </select>
          </label>
        </div>

        <div className="field" style={{ marginTop: 12 }}>
          <span>ジャンル（複数可）</span>
          <div className="checks">
            {GENRES.map((g) => (
              <label key={g.key}>
                <input type="checkbox" name="genres" value={g.key} defaultChecked={event?.genres.includes(g.key)} />
                {g.name}
              </label>
            ))}
          </div>
        </div>

        <label className="field" style={{ marginTop: 12 }}>
          <span>出来事の要約</span>
          <textarea name="summary" rows={5} defaultValue={event?.summary} />
        </label>

        <label className="field" style={{ marginTop: 12 }}>
          <span>情報のソース（URL・1行に1件）</span>
          <textarea name="source_urls" rows={3} defaultValue={(event?.source_urls ?? []).join("\n")} />
        </label>
        {event && event.source_urls.length > 0 && (
          <div className="tags" style={{ marginTop: 4 }}>
            {event.source_urls.map((url) => (
              <div key={url}>
                <a href={url} target="_blank" rel="noreferrer">{url}</a>
              </div>
            ))}
          </div>
        )}

        <h2>画像</h2>
        <p className="muted" style={{ marginTop: 0 }}>
          画像そのものは保存せず、URLだけを保持してアプリから表示します。収集時にソースのページ（Wikipedia の代表画像、なければ
          og:image）から自動で取得します。https のURLのみ有効です。
        </p>
        {imageMessage && <p className="notice">{imageMessage}</p>}
        {imageError && <p className="notice error">{imageError}</p>}
        <div className="row" style={{ alignItems: "flex-start" }}>
          {event?.image_url ? (
            <a href={event.image_url} target="_blank" rel="noreferrer">
              {/* eslint-disable-next-line @next/next/no-img-element -- external URL preview */}
              <img
                src={event.image_url}
                alt=""
                referrerPolicy="no-referrer"
                style={{ width: 160, height: 120, objectFit: "cover", borderRadius: 8, background: "#eee" }}
              />
            </a>
          ) : (
            <div
              className="muted"
              style={{ width: 160, height: 120, borderRadius: 8, background: "#f2f2f2", display: "grid", placeItems: "center" }}
            >
              画像なし
            </div>
          )}
          <div className="grow" style={{ display: "grid", gap: 8 }}>
            <label className="field grow">
              <span>画像URL（https）</span>
              <input type="url" name="image_url" defaultValue={event?.image_url ?? ""} placeholder="https://..." />
            </label>
            <label className="field grow">
              <span>画像の出典ページ（任意）</span>
              <input type="url" name="image_source_url" defaultValue={event?.image_source_url ?? ""} placeholder="https://..." />
            </label>
            {event && (
              <div>
                <button type="submit" formAction={refetchEventImage} formNoValidate>
                  ソースから画像を再取得
                </button>
                <span className="muted" style={{ marginLeft: 8 }}>（入力中の変更は保存されません）</span>
              </div>
            )}
          </div>
        </div>

        <h2>タグ（カンマ区切り）</h2>
        <div className="row">
          <label className="field grow">
            <span>人名</span>
            <input type="text" name="people" defaultValue={join(event?.people)} />
          </label>
          <label className="field grow">
            <span>地域</span>
            <input type="text" name="regions" defaultValue={join(event?.regions)} />
          </label>
        </div>
        <div className="row" style={{ marginTop: 8 }}>
          <label className="field grow">
            <span>国</span>
            <input type="text" name="countries" defaultValue={join(event?.countries)} />
          </label>
          <label className="field grow">
            <span>都市</span>
            <input type="text" name="cities" defaultValue={join(event?.cities)} />
          </label>
        </div>
        <div className="row" style={{ marginTop: 8 }}>
          <label className="field grow">
            <span>キーワード</span>
            <input type="text" name="keywords" defaultValue={join(event?.keywords)} />
          </label>
        </div>

        <div className="row" style={{ marginTop: 16 }}>
          <button type="submit" className="primary">保存</button>
          <a className="button" href={returnTo}>キャンセル</a>
        </div>
      </form>

      {event && (
        <form action={deleteEvent} style={{ display: "flex", alignItems: "center", gap: 12, flexWrap: "wrap" }}>
          <input type="hidden" name="id" value={event.id} />
          <input type="hidden" name="returnTo" value={returnTo} />
          <span className="muted">
            {event.origin === "ai" ? "AI収集" : event.origin === "manual" ? "手動追加" : "旧データ"} ・ 作成{" "}
            {new Date(event.created_at).toLocaleString("ja-JP")} ・ 更新 {new Date(event.updated_at).toLocaleString("ja-JP")}
          </span>
          <span style={{ marginLeft: "auto" }}>
            <DeleteEventButton title={event.title} published={event.status === "published"} />
          </span>
        </form>
      )}
    </>
  );
}
