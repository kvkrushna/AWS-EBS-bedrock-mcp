/**
 * Minimal structured JSON logger. CloudWatch parses JSON lines into fields,
 * so every log entry carries a correlationId for tracing prompt → tool → EBS.
 */
type Level = "debug" | "info" | "warn" | "error";

const LEVELS: Record<Level, number> = { debug: 10, info: 20, warn: 30, error: 40 };
const threshold = LEVELS[(process.env.LOG_LEVEL as Level) ?? "info"] ?? LEVELS.info;

export interface LogContext {
  correlationId?: string;
  [key: string]: unknown;
}

function emit(level: Level, msg: string, ctx: LogContext = {}): void {
  if (LEVELS[level] < threshold) return;
  console.log(JSON.stringify({ level, msg, ...ctx }));
}

export const logger = {
  debug: (msg: string, ctx?: LogContext) => emit("debug", msg, ctx),
  info: (msg: string, ctx?: LogContext) => emit("info", msg, ctx),
  warn: (msg: string, ctx?: LogContext) => emit("warn", msg, ctx),
  error: (msg: string, ctx?: LogContext) => emit("error", msg, ctx),
};