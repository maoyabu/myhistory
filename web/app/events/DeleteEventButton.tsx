"use client";

/** Delete button that asks for confirmation before submitting its form. */
export function DeleteEventButton({ title, published }: { title: string; published: boolean }) {
  return (
    <button
      type="submit"
      className="danger"
      onClick={(e) => {
        const message =
          `「${title}」を削除しますか？\nこの操作は元に戻せません。` +
          (published ? "\n公開中のため、アプリからも消えます。" : "");
        if (!window.confirm(message)) e.preventDefault();
      }}
    >
      この出来事を削除
    </button>
  );
}
