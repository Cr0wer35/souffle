// What a screen reads from the API, and where it stands: waiting, read, or failed.
import { useCallback, useEffect, useRef, useState } from "react";

export type Reading<T> =
  | { state: "loading"; data: T | undefined; retry: () => void }
  | { state: "ready"; data: T; retry: () => void }
  | { state: "failed"; data: undefined; retry: () => void };

/**
 * Reads now, again when `key` changes, and at each « Réessayer ». Asked again before the answer, only the last one is shown.
 * While a new period is read, the previous numbers stay in place (`data`), faded by the screen.
 */
export function useReading<T>(read: () => Promise<T>, key: string = ""): Reading<T> {
  const [state, setState] = useState<{ state: "loading" | "ready" | "failed"; data: T | undefined }>({ state: "loading", data: undefined });
  const last = useRef(0);
  const reader = useRef(read);
  reader.current = read;

  const run = useCallback(() => {
    const mine = ++last.current;
    setState((before) => ({ state: "loading", data: before.data }));
    reader.current().then(
      (data) => mine === last.current && setState({ state: "ready", data }),
      () => mine === last.current && setState({ state: "failed", data: undefined }),
    );
  }, []);

  useEffect(run, [run, key]);

  return { ...state, retry: run } as Reading<T>;
}
