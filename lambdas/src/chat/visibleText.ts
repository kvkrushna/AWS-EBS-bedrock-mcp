const OPEN_TAG = "<thinking";
const CLOSE_TAG = "</thinking>";

function holdbackPartialTag(raw: string): string {
  const lower = raw.toLowerCase();
  for (let n = CLOSE_TAG.length; n > 0; n--) {
    if (lower.endsWith(CLOSE_TAG.slice(0, n))) return raw.slice(0, -n);
  }
  for (let n = OPEN_TAG.length; n > 0; n--) {
    if (lower.endsWith(OPEN_TAG.slice(0, n))) return raw.slice(0, -n);
  }
  return raw;
}

/** Hide model thinking blocks while streaming (handles partial tags). */
export function visibleText(raw: string): string {
  const safe = holdbackPartialTag(raw);
  const out: string[] = [];
  let i = 0;
  const lower = safe.toLowerCase();

  while (i < safe.length) {
    const start = lower.indexOf(OPEN_TAG, i);
    if (start === -1) {
      out.push(safe.slice(i));
      break;
    }
    if (start > 0 && safe[start - 1] === "/") {
      i = start + 1;
      continue;
    }
    const tagEnd = start + OPEN_TAG.length;
    if (tagEnd < safe.length && !"> \n\r\t".includes(safe[tagEnd]!)) {
      i = start + 1;
      continue;
    }

    out.push(safe.slice(i, start));
    const end = lower.indexOf(CLOSE_TAG, start);
    if (end === -1) break;
    i = end + CLOSE_TAG.length;
  }

  return out.join("");
}
