"use client";

import { useEffect } from "react";

/** Scrolls the list to the event that was just saved (row id `event-<id>`). */
export function ScrollToSaved({ id }: { id: string }) {
  useEffect(() => {
    document.getElementById(`event-${id}`)?.scrollIntoView({ block: "center" });
  }, [id]);
  return null;
}
