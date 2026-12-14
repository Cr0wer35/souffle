import type { Day } from "../lib/api";
import { dayName, people } from "../lib/words";

/** People per day. Every day can be pointed at; a few are named underneath, the last one always. */
export function drawColumns(place: HTMLElement, days: Day[]): void {
  const most = Math.max(1, ...days.map((day) => day.active_accounts));
  const step = Math.ceil(days.length / 5);
  place.classList.toggle("dense", days.length > 40);
  place.ariaLabel = `Personnes par jour, ${days.length} jours. Le plus haut : ${people(most)}.`;
  place.replaceChildren(
    ...days.map(({ day, active_accounts }, index) => {
      const column = document.createElement("i");
      column.style.setProperty("--height", `${(active_accounts / most) * 100}%`);
      column.dataset["said"] = `${dayName(day)} : ${people(active_accounts)}`;
      if ((days.length - 1 - index) % step === 0) {
        const name = document.createElement("b");
        name.textContent = dayName(day);
        column.append(name);
      }
      return column;
    }),
  );
}
