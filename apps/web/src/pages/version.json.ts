import { INSTALLER } from "../components/installer";

// Read once a day by the app, which says when a newer version is out (`Updates/UpdateNotice.swift`). A number, never an
// address: the page it opens is written in the app.
export const GET = () => Response.json({ version: INSTALLER?.version ?? null });
