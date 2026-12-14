import type { ImageMetadata } from "astro";
import calendar from "../assets/apps/calendar.png";
import chatgpt from "../assets/apps/chatgpt.png";
import chrome from "../assets/apps/chrome.png";
import freeform from "../assets/apps/freeform.png";
import mail from "../assets/apps/mail.png";
import messages from "../assets/apps/messages.png";
import notes from "../assets/apps/notes.png";
import notion from "../assets/apps/notion.png";
import reminders from "../assets/apps/reminders.png";
import safari from "../assets/apps/safari.png";
import slack from "../assets/apps/slack.png";
import telegram from "../assets/apps/telegram.png";
import textedit from "../assets/apps/textedit.png";
import vscode from "../assets/apps/vscode.png";
import whatsapp from "../assets/apps/whatsapp.png";

// The apps Souffle writes in, in the order of the ribbon of the home page.
export const APPS = {
  mail: { name: "Mail", picture: mail },
  slack: { name: "Slack", picture: slack },
  notion: { name: "Notion", picture: notion },
  whatsapp: { name: "WhatsApp", picture: whatsapp },
  chrome: { name: "Chrome", picture: chrome },
  notes: { name: "Notes", picture: notes },
  vscode: { name: "VS Code", picture: vscode },
  messages: { name: "Messages", picture: messages },
  chatgpt: { name: "ChatGPT", picture: chatgpt },
  calendar: { name: "Calendrier", picture: calendar },
  safari: { name: "Safari", picture: safari },
  telegram: { name: "Telegram", picture: telegram },
  reminders: { name: "Rappels", picture: reminders },
  freeform: { name: "Freeform", picture: freeform },
  textedit: { name: "TextEdit", picture: textedit },
} satisfies Record<string, { name: string; picture: ImageMetadata }>;

export type App = keyof typeof APPS;
