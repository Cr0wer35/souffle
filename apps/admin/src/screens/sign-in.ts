import { askCode, enter, Refusal } from "../lib/api";
import { find, put } from "../lib/dom";

const SAID: Record<string, string> = {
  invalid_request: "Vérifiez l’adresse.",
  invalid_code: "Ce code n’est pas le bon, ou il n’est plus valable.",
  rate_limited: "Trop d’essais. Attendez un peu.",
  forbidden: "L’adresse de cette page n’est pas celle réglée sur le serveur.",
  unreachable: "Le serveur ne répond pas.",
};

const ask = find<HTMLFormElement>("[data-ask]");
const prove = find<HTMLFormElement>("[data-prove]");
const problem = find("[data-problem]");
let request = "";

/** The button waits, and a refusal is said in French. */
function onSubmit(form: HTMLFormElement, act: () => Promise<void>): void {
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const button = find<HTMLButtonElement>("button[type=submit]", form);
    button.disabled = true;
    problem.textContent = "";
    await act().catch((error: unknown) => {
      problem.textContent = (error instanceof Refusal && SAID[error.code]) || "Ça n’a pas marché. Réessayez.";
    });
    button.disabled = false;
  });
}

onSubmit(ask, async () => {
  const email = find<HTMLInputElement>("input", ask).value.trim();
  request = await askCode(email);
  put(prove, { email });
  [ask.hidden, prove.hidden] = [true, false];
  find("input", prove).focus();
});

onSubmit(prove, async () => {
  const input = find<HTMLInputElement>("input", prove);
  const code = input.value.replace(/\D/g, "");
  await enter(request, code).catch((error: unknown) => {
    input.select();
    throw error;
  });
  location.assign("/");
});

find("[data-again]").addEventListener("click", () => {
  find<HTMLInputElement>("input", prove).value = "";
  problem.textContent = "";
  [ask.hidden, prove.hidden] = [false, true];
});
