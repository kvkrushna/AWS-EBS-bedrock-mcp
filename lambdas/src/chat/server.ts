/**
 * Local Chat API (Express) — streams Agentic Core responses to the React UI.
 */
import express, { type Request, type Response } from "express";
import cors from "cors";

import { chatSseEvents, healthPayload } from "./chatStream";
import { corsOrigins } from "./config";

const PORT = Number(process.env.PORT ?? 8001);
const HOST = process.env.HOST ?? "127.0.0.1";

function sse(res: Response, payload: Record<string, unknown>) {
  res.write(`data: ${JSON.stringify(payload)}\n\n`);
}

const app = express();
app.use(
  cors({
    origin: corsOrigins(),
    credentials: true,
  }),
);
app.use(express.json({ limit: "1mb" }));

app.get("/api/health", (_req: Request, res: Response) => {
  try {
    res.json(healthPayload());
  } catch (err) {
    res.status(503).json({
      detail: err instanceof Error ? err.message : "Agentic Core unavailable",
    });
  }
});

app.post("/api/chat", async (req: Request, res: Response) => {
  try {
    res.setHeader("Content-Type", "text/event-stream");
    res.setHeader("Cache-Control", "no-cache");
    res.setHeader("X-Accel-Buffering", "no");

    for await (const chunk of chatSseEvents(req.body)) {
      res.write(chunk);
    }
    res.end();
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (res.headersSent) {
      sse(res, { type: "error", message: msg });
      res.end();
      return;
    }
    const status = msg.includes("message required") ? 400 : 503;
    res.status(status).json({ detail: msg });
  }
});

app.listen(PORT, HOST, () => {
  console.log(`Chat API listening on http://${HOST}:${PORT}`);
});
