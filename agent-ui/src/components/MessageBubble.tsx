import { useState } from "react";
import type { ChatMessage } from "../types";

interface Props {
  message: ChatMessage;
}

export function MessageBubble({ message }: Props) {
  const [copied, setCopied] = useState(false);
  const isUser = message.role === "user";

  async function copy() {
    await navigator.clipboard.writeText(message.content);
    setCopied(true);
    setTimeout(() => setCopied(false), 1500);
  }

  if (isUser) {
    return (
      <div className="message-row message-row--user">
        <div className="bubble bubble--user">{message.content}</div>
      </div>
    );
  }

  return (
    <div className="message-row message-row--assistant">
      <div className="avatar" aria-hidden="true">
        <span className="avatar__ring" />
        <span className="avatar__letter">O</span>
      </div>
      <div className="bubble bubble--assistant">
        <div className="bubble__text">
          {message.content || (message.streaming ? "…" : "")}
        </div>
        {message.content && !message.streaming && (
          <button
            type="button"
            className="copy-btn"
            onClick={copy}
            title="Copy response"
          >
            {copied ? "✓" : "⧉"}
          </button>
        )}
      </div>
    </div>
  );
}
