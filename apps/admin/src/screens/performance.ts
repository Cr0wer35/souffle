import { readPerformance, type Performance } from "../lib/api";
import { copy, find, onPeriod, put, screen } from "../lib/dom";
import { count, failure, lastDays, percent, seconds } from "../lib/words";
import { drawLine } from "./line";

function show(answer: Performance, days: number): void {
  const said = (value: number | null) => (value === null ? ["–", ""] : [seconds(value), "s"]) as [string, string];
  const [[median, medianUnit], [slowest, slowestUnit]] = [said(answer.median_ms), said(answer.slowest_ms)];
  const today = answer.days.at(-1)?.median_ms;
  put(document, {
    median,
    "median-unit": medianUnit,
    "median-note": "une sur deux va plus vite",
    slowest,
    "slowest-unit": slowestUnit,
    "slowest-note": "5 sur 100 dépassent ce temps",
    failed: percent(answer.failed, answer.calls),
    "failed-unit": "%",
    "failed-note": `${count(answer.failed)} sur ${count(answer.calls)} demandes`,
    now: today ? `aujourd’hui : ${seconds(today)} s` : `${days} jours`,
  });
  drawLine(find("[data-line]"), answer.days);
  showFailures(answer.failures);
  showVersions(answer.versions);
}

function showFailures(failures: Performance["failures"]): void {
  find("[data-none]").hidden = failures.length > 0;
  const lines = failures.map((one) => {
    const line = copy("#failure");
    put(line, { reason: failure(one.code), count: count(one.count) });
    return line;
  });
  find("[data-failures]").replaceChildren(...lines);
}

function showVersions(versions: Performance["versions"]): void {
  const most = Math.max(1, ...versions.map(({ macs }) => macs));
  const bars = versions.map(({ version, macs }) => {
    const bar = copy("#version");
    put(bar, { version: `Souffle ${version}`, macs: count(macs) });
    find("i", bar).style.setProperty("--long", `${(macs / most) * 100}%`);
    return bar;
  });
  find("[data-versions]").replaceChildren(...bars);
}

onPeriod(
  screen(
    async () => {
      const days = Number(find<HTMLInputElement>("[name=period]:checked").value);
      const { from, to } = lastDays(days);
      return { days, answer: await readPerformance(from, to) };
    },
    ({ days, answer }) => show(answer, days),
  ),
);
