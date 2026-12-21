"use client";

import { useState, type ReactNode } from "react";

const boxStyle = { width: 160, height: 120, borderRadius: 8 } as const;

/**
 * Image preview + image URL / credit inputs on the edit page.
 * The preview switches to the typed URL when the URL field loses focus.
 */
export function ImageUrlEditor({
  initialUrl,
  initialSourceUrl,
  children,
}: {
  initialUrl: string;
  initialSourceUrl: string;
  /** Extra controls under the inputs (e.g. the re-fetch button). */
  children?: ReactNode;
}) {
  const [previewUrl, setPreviewUrl] = useState(initialUrl);
  const [failedUrl, setFailedUrl] = useState<string | null>(null);

  const isHttps = /^https:\/\//i.test(previewUrl);
  const message = !previewUrl
    ? "画像なし"
    : !isHttps
      ? "https のURLを入力してください"
      : failedUrl === previewUrl
        ? "画像を読み込めません"
        : null;

  return (
    <div className="row" style={{ alignItems: "flex-start" }}>
      {message ? (
        <div
          className="muted"
          style={{ ...boxStyle, background: "#f2f2f2", display: "grid", placeItems: "center", textAlign: "center", fontSize: 12, padding: 8 }}
        >
          {message}
        </div>
      ) : (
        <a href={previewUrl} target="_blank" rel="noreferrer">
          {/* eslint-disable-next-line @next/next/no-img-element -- external URL preview */}
          <img
            key={previewUrl}
            src={previewUrl}
            alt=""
            referrerPolicy="no-referrer"
            onError={() => setFailedUrl(previewUrl)}
            style={{ ...boxStyle, objectFit: "cover", background: "#eee", display: "block" }}
          />
        </a>
      )}
      <div className="grow" style={{ display: "grid", gap: 8 }}>
        <label className="field grow">
          <span>画像URL（https）</span>
          <input
            type="url"
            name="image_url"
            defaultValue={initialUrl}
            placeholder="https://..."
            onBlur={(e) => setPreviewUrl(e.currentTarget.value.trim())}
          />
        </label>
        <label className="field grow">
          <span>画像の出典ページ（任意）</span>
          <input type="url" name="image_source_url" defaultValue={initialSourceUrl} placeholder="https://..." />
        </label>
        {children}
      </div>
    </div>
  );
}
