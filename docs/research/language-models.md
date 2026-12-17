# Language models worth measuring for a French-first consumer app

Read on 2026-12-14 unless a date is given. Jobs: **A** proofreading, **B** dictation clean-up (700 tokens in / 80 out, under 1 s p50), **C** meeting report (15,000 in / 2,500 out, 60 s allowed).
Labels: **[V]** vendor claim or vendor documentation. **[I]** independent measurement. **[calc]** computed here.

## 1. Verdict

1. **No public benchmark scores French correction for any current model.** The price, privacy and latency data narrow the field; only our own test set can pick the winner.
2. **Latency decides A/B, and nothing published proves any shortlisted model under 1 s.** The best non-reasoning figures work out at about 1.1-1.2 s, measured from the US. Measure from France first, quality second.
3. **Test Claude Haiku 5.5 with thinking disabled.** Effort `low` still thinks: 5.4 s to first token on Artificial Analysis's 1k-token workload. That is another workload than ours, so existing production timings are the real figure.
4. **The first-party Anthropic API has no EU processing.** EU needs Amazon Bedrock or Google Cloud, at +10 %.
5. **Price barely separates the A/B candidates** (0.25 to 1.08 $ per normal user per month). On C it does: Opus 5.5 costs 14 times DeepSeek V4.1 Flash.

### Shortlist

| Job | Candidate | Why | Disqualified if |
|---|---|---|---|
| A+B | `claude-haiku-5-5`, thinking disabled (baseline) | Joint cheapest proprietary model, 512-token cache minimum suits our prompt | Reasoning-like text leaks into the reply (documented risk), or p50 over 1 s through an EU route |
| A+B | `gemini-3.5-flash-lite`, thinking `minimal` | Fastest decoder of the four; Google positions it for sub-second targets [V]; EU multi-region | First token too slow at `minimal`; 3-4 times Haiku's price without a visible gain |
| A+B | `mistral-small-2603`, `reasoning_effort: none` | Best published non-reasoning latency with an EU endpoint; Predicted Outputs fits proofreading | Rewrites beyond the errors; not served on the EU endpoint |
| A+B | `gemma-4-26b-a4b` at OVHcloud (France, 4-bit version, fp4) | About the price of Haiku, hosted in France with no storage; level with Haiku in the French arena | Invalid JSON or format; quality lost to 4-bit (the public scores do not state their precision); slow from OVHcloud (no figure exists) |
| C | `claude-opus-5-5` (baseline) | First in the French arena and second on the COLE French benchmark | Only by cost, if a cheaper model matches its faithfulness |
| C | `claude-sonnet-5-5` | Half the price; fifth of 131 on COLE | More invented or missing decisions than Opus |
| C | `DeepSeek-V4.1-Flash-1017` at OVHcloud (France) | Lowest hallucination rate of the C candidates that have one (4.2 %, English), 14 times cheaper | French style too weak (arena 1021); unfaithful on French transcripts; over 60 s |

Reserves. A/B: `gpt-6-luna` at effort `none` (same price as Haiku, but 1.76 s to first token and a prompt too short to cache). C: `mistral-large-4-0` (EU, 6 times cheaper than Opus, no faithfulness figure) and `gemini-4-hydrogen`.

## 2. Monthly cost per user

Formulas:
- A/B, per call = (700 x input price + 80 x output price) / 1,000,000. Calls A+B: light 600, normal 2,400, heavy 8,000.
- C, per report = (15,000 x input price + 2,500 x output price) / 1,000,000. Reports: light 2, normal 8, heavy 40.
- Cached = 576 of the 700 input tokens read from cache, every call a hit, cache writes ignored. It is a best case.

Not included: **reasoning tokens, which bill as output**, taxes, and tokenizer differences (the same French text gives a different token count per vendor). For scale, 200 thinking tokens per call would roughly double Haiku's A/B cost.

### A + B ($)

| Model and route | $ per 1,000 calls | Light | Normal | Heavy | Normal, cached | Heavy, cached |
|---|---|---|---|---|---|---|
| claude-haiku-5-5, global | 0.110 | 0.07 | 0.26 | 0.88 | 0.14 | 0.47 |
| claude-haiku-5-5, EU (+10 %) | 0.121 | 0.07 | 0.29 | 0.97 | 0.15 | 0.51 |
| gemini-3.5-flash-lite, global | 0.410 | 0.25 | 0.98 | 3.28 | no | no |
| gemini-3.5-flash-lite, EU (+10 %) | 0.451 | 0.27 | 1.08 | 3.61 | no | no |
| mistral-small-2603, global | 0.153 | 0.09 | 0.37 | 1.22 | 0.18 | 0.60 |
| mistral-small-2603, EU (+10 %) | 0.168 | 0.10 | 0.40 | 1.35 | 0.20 | 0.66 |
| gemma-4-26b-a4b, OVHcloud (fp4) | 0.103 | 0.06 | 0.25 | 0.82 | no cached price | |
| gemma-4-26b-a4b-it, Scaleway (*) | 0.253 | 0.15 | 0.61 | 2.02 | no cached price | |
| Mistral-Small-3.2-24B, OVHcloud | 0.095 | 0.06 | 0.23 | 0.76 | no cached price | |
| mistral-small-3.2-24b, Scaleway (*) | 0.156 | 0.09 | 0.38 | 1.25 | no cached price | |
| gpt-6-luna, global | 0.110 | 0.07 | 0.26 | 0.88 | prompt too short | |
| gpt-6-luna, EU (+10 %) | 0.121 | 0.07 | 0.29 | 0.97 | prompt too short | |
| gemini-3.1-flash-lite, EU (+10 %) | 0.325 | 0.19 | 0.78 | 2.60 | no | no |
| ministral-14b-2512, EU (+10 %) | 0.172 | 0.10 | 0.41 | 1.37 | 0.14 | 0.46 |
| qwen3.8-27b, OVHcloud | 0.584 | 0.35 | 1.40 | 4.67 | no cached price | |
| gpt-oss-120b, Groq (US) | 0.288 | 0.17 | 0.69 | 2.30 | not computed | |
| gpt-oss-120b, Cerebras (**) | 0.305 | 0.18 | 0.73 | 2.44 | not computed | |
| claude-sonnet-5-5 (for scale) | 2.200 | 1.32 | 5.28 | 17.60 | 2.65 | 8.84 |

(*) Converted from euros at 0.85 € per $, the rate implied by Mistral's own two-currency price list. (**) Third-party price, not found on an official page.

**What caching changes.** It roughly halves Haiku (0.26 to 0.14 $) and Mistral Small 4 (0.37 to 0.18 $). It only works if the fixed prefix reaches the minimum size:

| Vendor | Minimum prefix | Our 700-token prompt |
|---|---|---|
| Anthropic, the three 5.5 models | 512 tokens ([Bedrock caching](https://docs.aws.amazon.com/bedrock/latest/userguide/prompt-caching.html)) | Cacheable if the fixed part is at least 512 |
| Mistral | 64-token blocks, hit not guaranteed ([pricing](https://docs.mistral.ai/inference/pricing)) | Cacheable |
| OpenAI gpt-6-luna | 1,024 tokens ([model page](https://developers.openai.com/api/docs/models/gpt-6-luna)) | Not cacheable |
| Google | 4,096 tokens for every model listed; Flash-Lite is not listed ([caching](https://aistudio.google.com/docs/caching)) | Treat as not cacheable |

Anthropic bills a cache write at 1.25 times the input price for 5 minutes, so the gain depends on total app traffic sharing one identical prefix.

### C ($)

| Model and route | Per report | Light | Normal | Heavy |
|---|---|---|---|---|
| claude-opus-5-5, global | 0.1100 | 0.22 | 0.88 | 4.40 |
| claude-opus-5-5, EU (+10 %) | 0.1210 | 0.24 | 0.97 | 4.84 |
| claude-sonnet-5-5, global | 0.0550 | 0.11 | 0.44 | 2.20 |
| claude-sonnet-5-5, EU (+10 %) | 0.0605 | 0.12 | 0.48 | 2.42 |
| DeepSeek-V4.1-Flash-1017, OVHcloud | 0.0078 | 0.02 | 0.06 | 0.31 |
| mistral-large-4-0, EU (+10 %) | 0.0173 | 0.03 | 0.14 | 0.69 |
| gemini-4-hydrogen, global | 0.0413 | 0.08 | 0.33 | 1.65 |
| gpt-6.1-sol, EU (+10 %) | 0.0605 | 0.12 | 0.48 | 2.42 |
| gpt-6.1-terra, EU (+10 %) | 0.0302 | 0.06 | 0.24 | 1.21 |
| claude-haiku-5-5, global (for scale) | 0.0027 | 0.01 | 0.02 | 0.11 |

Opus 5.5 always thinks, so its real cost is higher: 2,500 thinking tokens would bring a report to 0.16 $.

## 3. Prices and platform facts (official pages) [V]

### Price, $ per million tokens

| Model id | In | Cached in | Out | Source |
|---|---|---|---|---|
| claude-haiku-5-5 (prompts up to 100k) | 0.10 | 0.01 | 0.50 | [Anthropic pricing](https://platform.claude.com/docs/en/about-claude/pricing) |
| claude-sonnet-5-5 | 2 | 0.10 | 10 | same |
| claude-opus-5-5 | 4 | 0.20 | 20 | same |
| mistral-small-2603 | 0.15 | 0.015 | 0.60 | [Mistral pricing](https://docs.mistral.ai/inference/pricing) |
| mistral-large-4-0 | 0.70 | 0.07 | 2.10 | same |
| ministral-3 14B / 8B / 3B | 0.20 / 0.15 / 0.10 | 10 % | same as input | same |
| gemini-3.5-flash-lite | 0.30 | 0.03 | 2.50 | [Google pricing](https://aistudio.google.com/docs/pricing) |
| gemini-3.1-flash-lite | 0.25 | 0.025 | 1.50 | same |
| gemini-4-hydrogen | 1.50 | 0.075 | 7.50 | same |
| gemini-3.8-flash, until 31 Dec 2026 | 0.75 | 0.075 | 3.75 | same |
| gemini-3.8-flash, from 1 Jan 2027 | 1.50 | 0.15 | 7.50 | same |
| gpt-6-luna | 0.10 | 0.01 | 0.50 | [OpenAI pricing](https://developers.openai.com/api/docs/pricing) |
| gpt-5.4-mini | 0.75 | 0.075 | 4.50 | same |
| gpt-6.1-terra / gpt-6.1-sol | 1 / 2 | 0.05 / 0.10 | 5 / 10 | same |
| OVHcloud gemma-4-26b-a4b | 0.10 | none shown | 0.41 | [OVHcloud catalogue](https://www.ovhcloud.com/en/public-cloud/ai-endpoints/catalog/) |
| OVHcloud Mistral-Small-3.2-24B | 0.10 | none shown | 0.31 | same |
| OVHcloud DeepSeek-V4.1-Flash-1017 | 0.31 | none shown | 1.25 | same |
| OVHcloud Qwen3.8-27B | 0.47 | none shown | 3.19 | same |
| OVHcloud gpt-oss-120b | 0.09 | none shown | 0.47 | same |
| OVHcloud Olala-v1.0-mini-7A1B | free | - | free | same |
| Scaleway gemma-4-26b-a4b-it | 0.25 € | none shown | 0.50 € | [Scaleway pricing](https://www.scaleway.com/en/pricing/model-as-a-service/) (search extract) |
| Scaleway mistral-small-3.2-24b | 0.15 € | none shown | 0.35 € | same |
| Scaleway qwen3.8-27b | 0.60 € | 0.12 € | 3.30 € | same |
| Groq gpt-oss-120b / 20b | 0.33 / 0.17 | 50 % off | 0.71 / 0.36 | [Groq models](https://console.groq.com/docs/models) |
| Groq qwen/qwen3.8-27b (preview) | 0.80 | not checked | 4.00 | same |

Notes:
- EU routes cost +10 % at Anthropic (through Bedrock or Google Cloud), Mistral, Google Cloud and OpenAI. For Gemini 4 Hydrogen the +10 % was not read explicitly.
- Mistral's marketing FAQ still shows an older 0.5 / 1.5 $ example; the documentation price is used here.
- Scaleway's website refuses automated reading, so its prices come from search extracts. **Check them before deciding.**

### Features, EU, data, limits, end of life

All candidates below support JSON-schema output and streaming.

| Model | EU processing | Retention and training | New-account limits | End of life |
|---|---|---|---|---|
| Claude 5.5 models | Not on the first-party API: `inference_geo` is `global` or `us` ([residency](https://platform.claude.com/docs/en/manage-claude/data-residency)). Bedrock EU profiles or Google Cloud `eu` | Not used for training without permission. Official pages conflict on retention: "not retained by default" ([docs](https://platform.claude.com/docs/en/manage-claude/api-and-data-retention)) against deletion within 30 days ([privacy centre](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data)). Zero retention on request, through sales | Start tier 4,000 requests/min, 2M input tokens/min, 500 $/month cap; a new account may start lower ([limits](https://platform.claude.com/docs/en/api/rate-limits)) | Not before 7 Oct 2027 (Haiku), 28 Sep 2027 (Sonnet), 22 Sep 2027 (Opus) ([models](https://platform.claude.com/docs/en/models/overview)) |
| Mistral Small 4, Large 4 | `api.eu.mistral.ai`, EU and EFTA data centres. Model list varies by region: call `models.list` first ([regional](https://docs.mistral.ai/inference/regional-inference)) | 30 rolling days for abuse monitoring ([privacy policy](https://legal.mistral.ai/terms/privacy-policy/)); zero retention on request, stateless calls only ([ZDR](https://docs.mistral.ai/admin/monitor-comply/zero-data-retention)). Training opt-out is a separate switch; its default for paid API was not established. Preview and Labs models can be used for training regardless ([terms](https://legal.mistral.ai/terms/commercial-terms-of-service/)) | Shown only in the admin panel | None announced. Large 3 and Medium 3.5 retire 30 Apr 2027 ([models](https://docs.mistral.ai/getting-started/models/models_overview/)) |
| Gemini 3.5 Flash-Lite | Google Cloud `eu` multi-region, processing in the EU ([model page](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/3-5-flash-lite)). The developer API gives no location guarantee | Paid tier: not used to improve products; free tier is. Logs up to 55 days on the developer API ([logs](https://aistudio.google.com/docs/logs-policy)); zero retention by approval ([ZDR](https://aistudio.google.com/docs/zdr)) | Tier 1: 250 $/month cap, 10 $ per 10 min ([limits](https://aistudio.google.com/docs/rate-limits)) | Google Cloud: 21 Jul 2027 or later |
| Gemini 4 Hydrogen | `eu` multi-region listed ([model page](https://docs.cloud.google.com/gemini-enterprise-agent-platform/models/gemini/4-hydrogen)) | As above | As above | None announced |
| gpt-6-luna | `eu.api.openai.com`, set per project, needs sales approval ([residency](https://developers.openai.com/api/docs/guides/data-residency)) | Not trained on by default; 30-day abuse logs; zero retention by approval | 5,000 requests/min, 2M tokens/min | None announced |
| OVHcloud models | Gravelines, France | "Data is not stored or shared during or after model use" ([docs repo](https://github.com/ovh/docs)) | 400 requests/min per project and model | Three months' notice. Llama 3.3 70B and Qwen3.6-27B end 10 Feb 2027 |
| Scaleway models | Paris | Zero retention by default, except failed requests kept up to 2 weeks; no training ([docs repo](https://github.com/scaleway/docs-content)) | 300 requests/min, 200k tokens/min; more once identity is verified | None for Gemma 4 26B or Mistral Small 3.2 |
| Groq | Not offered on the page read; stored data sits in the US | No retention by default, switch for all ([data](https://console.groq.com/docs/your-data)) | 1,000 requests/min, 250k tokens/min | Llama 3.1 8B and 3.3 70B already closed to developers ([deprecations](https://console.groq.com/docs/deprecations)) |
| Cerebras | None found | Says it keeps no inputs or outputs ([privacy policy](https://www.cerebras.ai/privacy-policy), search extract) | Not established | - |

Google lineup, two traps:
- **`gemini-3.1-flash-lite` shuts down on 7 May 2027** ([deprecations](https://aistudio.google.com/docs/deprecations)). Do not build on it.
- **`gemini-4-hydrogen` is now the default Flash-class model**, but its lowest thinking level is `low`, and `MINIMAL` returns an error. It is out for A/B.

Thinking controls for A/B: Haiku can disable thinking, and the docs warn it then "sometimes writes reasoning-like text in the reply" more often ([prompting guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-haiku-5-5)). Mistral Small 4 takes `none` or `high`. Flash-Lite 3.5 defaults to `minimal`. gpt-6-luna accepts `none`.

## 4. Independent evidence on French [I]

### Correction: no figure exists for these models

| Source | What it shows | Limit |
|---|---|---|
| [arXiv 2612.08502](https://arxiv.org/abs/2612.08502), 5 Dec 2026 | Five large models correct 104 French learner texts; their edits agree at F1 0.77 | No reference correction, so no accuracy. None of our A/B candidates |
| [arXiv 2609.10810](https://arxiv.org/abs/2609.10810) | Unprompted models over-correct; a minimal-edit instruction plus examples helps | English only |
| [INTED 2026](https://library.iated.org/view/JEBALI2026LEG) | A fine-tuned Llama 3.1 beats rule-based and general models | Authors' own claim; abstract gives no figure |

The open model behind a related paper is [llama3.1-gec-strict](https://huggingface.co/adeljebali/llama3.1-gec-strict) (8B, French, 4.9 GB at 4 bits). Its card says Apache 2.0, but it derives from Llama 3.1, whose own licence also needs checking.

### General French

- **compar:IA** is the French government's arena: 131 models, 249,000 votes, updated 14 Dec 2026 ([ranking](https://arene.comparia.beta.gouv.fr/ranking)). It measures preference, not correctness.
- **COLE** is a 23-task French understanding benchmark ([site](https://colebenchmark.org/), snapshot 26 Nov 2026, ICLR 2026 workshop). Part of it is Quebec French. The site's data files describe themselves as mock-ups that regroup the original leaderboard. "Grammar" below is the mean of its three grammaticality tests [calc]; they test spotting the correct sentence, not fixing a wrong one.
- **Vectara** measures hallucination when summarising **English** text, 30 Nov 2026 ([leaderboard](https://github.com/vectara/hallucination-leaderboard)). It must not be read as a French score.

| Model | compar:IA score (rank range) | COLE overall | COLE grammar | Vectara, English |
|---|---|---|---|---|
| claude-opus-5-5 | 1177 (1-4) | 85.2 | 92.9 | 9.9 % |
| claude-sonnet-5-5 | 1107 (6-22) | 79.5 | 92.1 | absent |
| claude-haiku-5-5 | 1069 (16-47) | 71.2 | 86.5 | absent |
| gemini-3.5-flash-lite | 1099 (4-36) | absent | absent | absent |
| gemini-4-hydrogen | 1072 (9-52) | absent | absent | absent |
| gpt-6.1-sol | 1122 (4-14) | absent | absent | absent |
| gpt-6-luna | 1043 (35-65) | absent | absent | absent |
| mistral-large-4-0 | 1053 (24-62) | not identifiable | - | absent |
| mistral-small-2603 | 1043 (40-62) | absent | absent | 9.5 % |
| mistral-small-2506 (3.2) | 1030 (50-69) | absent | absent | absent |
| gemma-4-26b-a4b-it | 1073 (19-37) | unusable | unusable | 5.2 % |
| deepseek-v4-1-flash | 1021 (44-86) | 74.8 | 91.6 | 4.2 % |
| qwen3.8-27b | 974 (83-110) | 73.3 | 91.5 | absent |
| gpt-oss-120b | 956 | 67.6 | 89.2 | 14.2 % |

How to read it:
- **The two French sources disagree on open models.** Qwen 3.8 27B and DeepSeek do well on COLE and poorly in the arena. Arena votes reward style; COLE rewards classification.
- **Haiku 5.5 is weak on COLE grammar** (86.5, below Haiku 4.5 at 89.8). One of the three tests appears to have only 77 items, so treat it as a warning, not a verdict.
- **Gemma 4 on COLE is at chance level** (32.0 against 34.4 for random answers). That suggests its answers were not parsed, so it says nothing about its French. It is a reason to test its JSON early.
- COLE lists `mistral-large-latest` without a version, so it is not attributed to Large 4.
- Mistral models drop in the arena once formatting is controlled for: Small 4 from 9th to 33rd ([arXiv 2610.01316](https://arxiv.org/abs/2610.01316), 30 Sep 2026).
- Artificial Analysis has a [French index](https://artificialanalysis.ai/models/multilingual/french) (Global-MMLU-Lite), but none of the shortlisted models was seen in it.
- The arena.ai French board refuses automated reading. Only a search extract was seen, for gpt-6-luna at max effort: 98th of 306.

For C, no figure was found on French meeting summaries by current large models. The closest paper covers models up to 8B ([IWSDS 2026](https://aclanthology.org/2026.iwsds-1.17)).

## 5. Independent latency [I]

Source: Artificial Analysis, 14 Dec 2026, last five days, measured from Google Cloud us-central1, **not from Europe** ([method](https://artificialanalysis.ai/methodology/performance-benchmarking)). Two definitions matter:
- Output speed already includes the wait for the first token, so the total below is slightly pessimistic.
- For models that expose their reasoning, "first token" is the first **reasoning** token.

Estimated A/B time = first token on the 1k-token workload + 80 / output speed [calc].

| Model | First token | Tokens/s | Estimated total |
|---|---|---|---|
| [mistral-small-4, non-reasoning](https://artificialanalysis.ai/models/mistral-small-4-non-reasoning/providers) | 0.52 s | 129 | 1.1 s |
| [ministral-3-8b](https://artificialanalysis.ai/models/ministral-3-8b/providers) | 0.50 s | 127 | 1.1 s |
| [gemma-4-26b-a4b, non-reasoning](https://artificialanalysis.ai/models/gemma-4-26b-a4b-non-reasoning/providers) (median host) | 0.41 s | 104 | 1.2 s |
| [ministral-3-14b](https://artificialanalysis.ai/models/ministral-3-14b/providers) | 0.59 s | 96 | 1.4 s |
| [mistral-small-3.2](https://artificialanalysis.ai/models/mistral-small-3-2/providers) (DeepInfra) | 0.27 s | 59 | 1.6 s |
| [gpt-6-luna, effort none](https://artificialanalysis.ai/models/gpt-6-luna) | 1.76 s | 127 | 2.4 s |
| [claude-haiku-5-5, effort low](https://artificialanalysis.ai/models/claude-haiku-5-5) | 5.44 s | 222 | 5.8 s |
| [gemini-3.5-flash-lite](https://artificialanalysis.ai/models/gemini-3-5-flash-lite), with reasoning | 5.11 s | about 300 | not comparable |

- Haiku without thinking and Flash-Lite at `minimal` have **no published figure**. They are the two fastest decoders of the shortlist, so they have the most to gain.
- **Groq, Cerebras and Nebius look faster than they are for us.** On the 1k workload gpt-oss-120b shows 0.19 s (Cerebras) and 0.25 s (Groq), but that is the first reasoning token. On the headline workload, the first answer token comes at 1.5 s and 5.3 s ([providers](https://artificialanalysis.ai/models/gpt-oss-120b/providers)).
- No figure exists for OVHcloud.

Two ways to shorten the answer: return only the edits in the JSON instead of the whole paragraph, and use Mistral's Predicted Outputs, built for small edits of a known text [V].

For C, estimated time = time to first answer + 2,500 / speed [calc]. **Rough only**: the rows mix effort levels and AA workloads, none is a 15,000-token French prompt, and speed already counts the wait. At their highest effort, AA shows Opus 5.5 and Sonnet 5.5 taking several minutes to answer. Use the production timing of Opus as the baseline.

| Model | Estimate |
|---|---|
| claude-sonnet-5-5, high | about 24 s |
| gemini-4-hydrogen, high | about 26 s |
| claude-opus-5-5, medium | about 35 s |
| deepseek-v4.1-flash-1017, reasoning on | about 49 s |
| mistral-large-4, high (its default) | about 74 s; also try `low` or `medium` |

## 6. Running on the Mac

| Option | French | Limits | Verdict |
|---|---|---|---|
| Apple on-device model | Supported ([Apple](https://support.apple.com/en-us/121115)) | M1 or later, macOS 27, Apple Intelligence switched on, 8 to 14 GB of storage. The model changes with the OS ([Apple](https://developer.apple.com/documentation/updates/foundationmodels)), so quality can move without us. Context of 8,192 tokens according to a [third party](https://rits.shanghai.nyu.edu/ai/apple-foundation-models-macos-27/): too short for C | Free side test for A/B |
| Apple Private Cloud Compute | Not stated on the page | The page covers App Store apps (plus TestFlight and ad hoc), small-business programme, under 2M downloads, daily quota ([Apple](https://developer.apple.com/private-cloud-compute/)). Silent on direct downloads | Not usable for a DMG unless Apple confirms |
| Olala-v1.0-mini-7A1B, MLX | English + 36 languages; no independent French score | Apache 2.0, 5.4 GB, about 86 tokens/s on a 16 GB M5 [V]. Needs the vendor's own MLX fork; M1 needs a workaround ([card](https://huggingface.co/OVHaiLLM/Olala-v1.0-mini-7A1B-MLX)) | Test it on OVHcloud, where it is free, before any local work |
| Small Gemma models | compar:IA: gemma-3-4b 1003, gemma-3n-e4b 997 | Gemma-3-4B falls from 62.4 to 61.1 on French with typos ([arXiv 2610.33493](https://arxiv.org/abs/2610.33493)) | Weaker than the API candidates |

Apple reports quality only for a pooled group of eight languages that includes French ([Apple research](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models), 8 Jun 2026, updated 9 Sep), so there is **no French figure**.

MLX models can be plugged into Apple's framework with [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) (MIT).

### Rule-based French checkers

| Tool | Licence | State | Inside an AGPL app |
|---|---|---|---|
| [LanguageTool](https://github.com/languagetool-org/languagetool) | LGPL-2.1 | v6.8, active, Java | Compatible. Ships a Java runtime, or runs on our server |
| [Grammalecte](https://grammalecte.net/) | GPL-3 | 2.3; taken over by the company Algoo in January 2026. Python and JavaScript. Designed to avoid false alarms | Compatible: GPLv3 and AGPLv3 code can be combined ([FSF](https://www.gnu.org/licenses/license-list.html)) |
| [Hunspell](https://github.com/hunspell/hunspell) | LGPL / GPL / MPL | Active. Spelling only, no agreement | Compatible. The French dictionary has its own licence, not verified |

Commercial use is allowed by these licences if their terms are respected; a closed-source edition of the app could not embed Grammalecte. This is a reading of the licences, **not legal advice**.

LanguageTool's public API forbids automated requests and allows 20 a minute ([terms](https://dev.languagetool.org/public-http-api)): self-host it.

No published comparison gives recall or precision for these tools against language models in French. Include one as a free baseline: it costs nothing to add to the test, and it can also flag over-correction.

## 7. Left out, and why

| Model | Reason |
|---|---|
| gemini-3.1-flash-lite | Shuts down 7 May 2027. Its better arena score belongs to the preview version |
| gemini-2.5-flash-lite | 0.10 / 0.40 $ and 3.3 % on Vectara, but closed to accounts that never used Gemini 2.5 ([deprecations](https://aistudio.google.com/docs/deprecations)) |
| gpt-5.4-nano | 3.1 % on Vectara and arena 1045, but twice the price of gpt-6-luna with the same arena level; same EU approval step |
| gemini-3.8-flash | Doubles in price on 1 Jan 2027, when it matches Hydrogen; no `minimal` level |
| Mistral Medium 3.5, Large 3 | Retire 30 Apr 2027 |
| Ministral 3 | 19 to 24 % hallucination in English (Vectara); no French score |
| gpt-oss-120b / 20b | Among the lowest current models in the French arena (956 / 907); always reason |
| Qwen 3.8 27B | 5 times Haiku's price, arena 974. Good COLE score: first reserve if the open models disappoint |
| Llama 3.3 70B | Ends at OVHcloud 10 Feb 2027; arena 981 |
| Dedicated French correction model from Mistral | None found |

## 8. Suggested measurement order

1. **Latency from France**, real prompt, 200 calls per candidate, p50 and p95. Drop anything over 1 s.
2. **A**: real French paragraphs with known corrections, plus already-correct ones. Count errors fixed, errors missed and **unneeded changes**, since over-correction is the documented failure.
3. **B**: same, plus checks that no word of content is lost.
4. **C**: 10 to 20 French transcripts, decisions and figures checked by hand against the source. Count inventions and omissions separately.
5. Record real token counts, including reasoning, and recompute section 2.

## 9. Not established

The links were read one by one during the research, or come from search extracts where marked; they were not re-tested in bulk at the end.

- Any French correction score (precision, recall, F0.5) for a current model.
- Any French faithfulness score for C. Sonnet 5.5, Haiku 5.5, Mistral Large 4, Hydrogen and gpt-6-luna are also absent from the English one.
- The CNRS French LLM leaderboard: its page returned 404.
- Latency from Europe for every candidate; any latency for OVHcloud; Haiku without thinking; Flash-Lite at `minimal`.
- Whether Mistral Small 4 and Large 4 are served on the EU endpoint today. Needs an account.
- Mistral's default training setting for paid API accounts, and its new-account limits.
- Which Anthropic retention statement applies by default (30 days or none).
- Nebius: EU region and retention (price page refuses automated reading). Cerebras: official prices and any EU region.
- Whether Apple allows Private Cloud Compute outside the App Store.
- The French score of Apple's on-device model, and of Olala.
