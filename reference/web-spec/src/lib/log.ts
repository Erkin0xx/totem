type Level = "INFO" | "WARN" | "ERROR";

function write(level: Level, context: string, value?: unknown) {
  const line = value === undefined ? `[${level}] ${context}` : `[${level}] ${context} ${format(value)}`;
  if (level === "ERROR") console.error(line);
  else if (level === "WARN") console.warn(line);
  else console.log(line);
}

function format(value: unknown): string {
  if (value instanceof Error) return value.message;
  if (typeof value === "string") return value;
  try {
    return JSON.stringify(value);
  } catch {
    return String(value);
  }
}

export const log = {
  info: (context: string, value?: unknown) => write("INFO", context, value),
  warn: (context: string, value?: unknown) => write("WARN", context, value),
  error: (context: string, value?: unknown) => write("ERROR", context, value),
};
