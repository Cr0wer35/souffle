// The door: an address, then the six-digit code it receives.
import { useRef, useState, type SubmitEvent } from "react";

import { Mascot } from "@/components/office/Mascot";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { InputOTP, InputOTPGroup, InputOTPSlot } from "@/components/ui/input-otp";
import { askCode, enter, Refusal } from "@/lib/api";
import { cn } from "@/lib/utils";

const SAID: Record<string, string> = {
  invalid_request: "Vérifiez l’adresse.",
  invalid_code: "Ce code n’est pas le bon, ou il n’est plus valable.",
  rate_limited: "Trop d’essais. Attendez un peu.",
  forbidden: "L’adresse de cette page n’est pas celle réglée sur le serveur.",
  unreachable: "Le serveur ne répond pas.",
};

const said = (error: unknown) => (error instanceof Refusal && SAID[error.code]) || "Ça n’a pas marché. Réessayez.";

export default function SignIn() {
  const [email, setEmail] = useState("");
  const [request, setRequest] = useState<string>();
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const codeField = useRef<HTMLInputElement>(null);

  /** The button waits, and a refusal is said in French. */
  async function act(event: SubmitEvent, step: () => Promise<void>): Promise<void> {
    event.preventDefault();
    setBusy(true);
    setProblem("");
    await step().catch((error: unknown) => setProblem(said(error)));
    setBusy(false);
  }

  const ask = (event: SubmitEvent) =>
    act(event, async () => {
      setRequest(await askCode(email.trim()));
      setCode("");
    });

  const prove = (event: SubmitEvent) =>
    act(event, async () => {
      try {
        await enter(request!, code);
      } catch (error) {
        codeField.current?.select();
        throw error;
      }
      location.assign("/");
    });

  return (
    <main className="flex min-h-svh items-start justify-center px-5 pt-[14vh] pb-10">
      <div className="flex w-full max-w-[360px] flex-col items-center text-center">
        <Mascot className="h-[104px]" />
        <h1 className="mt-6 font-heading text-[30px] leading-tight font-bold tracking-[-0.02em]">Qui est là&nbsp;?</h1>
        {request === undefined ? (
          <form onSubmit={(event) => void ask(event)} className="mt-6 grid w-full gap-3">
            <label htmlFor="email" className="text-[14px] text-muted-foreground">
              Votre adresse e-mail
            </label>
            <Input
              id="email"
              type="email"
              autoComplete="email"
              required
              autoFocus
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              aria-invalid={problem ? true : undefined}
              aria-describedby="problem"
              className="h-12 rounded-[14px] px-4 text-center text-[16px] font-medium shadow-none focus-visible:border-lime-600 focus-visible:ring-3 focus-visible:ring-lime-600/25 aria-invalid:border-red-text aria-invalid:ring-red-text/15"
            />
            <Problem said={problem} />
            <Button type="submit" disabled={busy} className="h-12 rounded-[14px] text-[15px] font-semibold">
              Recevoir un code
            </Button>
          </form>
        ) : (
          <form onSubmit={(event) => void prove(event)} className="mt-6 grid w-full justify-items-center gap-3">
            <label htmlFor="code" className="text-[14px] leading-5 text-pretty break-words text-muted-foreground">
              Si <b className="font-semibold text-ink">{email.trim()}</b> a sa place ici, un code vient d’y arriver.
            </label>
            <InputOTP
              id="code"
              ref={codeField}
              maxLength={6}
              pattern="^[0-9]+$"
              inputMode="numeric"
              autoComplete="one-time-code"
              autoFocus
              required
              value={code}
              onChange={(value) => setCode(value)}
              aria-invalid={problem ? true : undefined}
              aria-describedby="problem"
              containerClassName="my-1 justify-center"
            >
              <InputOTPGroup className="gap-2 has-aria-invalid:border-0 has-aria-invalid:ring-0">
                {[0, 1, 2, 3, 4, 5].map((index) => (
                  <InputOTPSlot
                    key={index}
                    index={index}
                    aria-invalid={problem ? true : undefined}
                    className={cn(
                      "h-14 w-12 rounded-[12px] border font-heading text-[26px] font-bold tabular-nums first:rounded-[12px] last:rounded-[12px]",
                      "data-[active=true]:border-lime-600 data-[active=true]:ring-3 data-[active=true]:ring-lime-600/25",
                      "aria-invalid:border-red-text data-[active=true]:aria-invalid:border-red-text data-[active=true]:aria-invalid:ring-red-text/15",
                    )}
                  />
                ))}
              </InputOTPGroup>
            </InputOTP>
            <Problem said={problem} />
            <Button type="submit" disabled={busy || code.length < 6} className="h-12 w-full rounded-[14px] text-[15px] font-semibold">
              Entrer
            </Button>
            <Button
              type="button"
              variant="ghost"
              onClick={() => {
                setRequest(undefined);
                setCode("");
                setProblem("");
              }}
              className="h-9 rounded-[10px] px-3 text-[13px] font-normal text-muted-foreground hover:text-ink"
            >
              Changer d’adresse
            </Button>
          </form>
        )}
      </div>
    </main>
  );
}

/** What went wrong, right under the field it concerns; the place is kept, so nothing moves when it appears. */
function Problem({ said }: { said: string }) {
  return (
    <p id="problem" role="alert" className="-mt-1 min-h-5 w-full text-[13px] leading-5 text-pretty text-red-text">
      {said}
    </p>
  );
}
