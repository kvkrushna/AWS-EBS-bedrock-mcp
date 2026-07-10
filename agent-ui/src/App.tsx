import { useCallback, useEffect, useRef, useState } from "react";
import {
  checkHealth,
  getSessionId,
  setSessionId,
  streamChat,
} from "./api/client";
import type { ChatMessage } from "./types";
import { ChatHeader } from "./components/ChatHeader";
import { ChatInput } from "./components/ChatInput";
import { MessageList } from "./components/MessageList";

const WELCOME: ChatMessage = {
  id: "welcome",
  role: "assistant",
  content:
    "Hello! How can I assist you with your accounts payable or invoice needs today?",
};

function uid() {
  return crypto.randomUUID();
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([WELCOME]);
  const [input, setInput] = useState("");
  const [loading, setLoading] = useState(false);
  const [apiOk, setApiOk] = useState<boolean | null>(null);
  const [apiError, setApiError] = useState<string | null>(null);
  const sessionRef = useRef<string | null>(getSessionId());

  useEffect(() => {
    let cancelled = false;

    const poll = async () => {
      const h = await checkHealth();
      if (cancelled) return;
      setApiOk(h.ok);
      setApiError(h.detail ?? null);
      if (!h.ok) {
        window.setTimeout(poll, 3000);
      }
    };

    poll();
    return () => {
      cancelled = true;
    };
  }, []);

  const send = useCallback(async () => {
    const text = input.trim();
    if (!text || loading) return;

    const userMsg: ChatMessage = { id: uid(), role: "user", content: text };
    const assistantId = uid();
    const assistantMsg: ChatMessage = {
      id: assistantId,
      role: "assistant",
      content: "",
      streaming: true,
    };

    setMessages((prev) => [...prev, userMsg, assistantMsg]);
    setInput("");
    setLoading(true);

    try {
      const final = await streamChat(
        text,
        sessionRef.current,
        (delta) => {
          setMessages((prev) =>
            prev.map((m) =>
              m.id === assistantId ? { ...m, content: m.content + delta } : m,
            ),
          );
        },
        (sid) => {
          sessionRef.current = sid;
          setSessionId(sid);
        },
      );

      setMessages((prev) =>
        prev.map((m) =>
          m.id === assistantId
            ? { ...m, content: final || m.content, streaming: false }
            : m,
        ),
      );
    } catch (err) {
      const msg = err instanceof Error ? err.message : "Something went wrong";
      setMessages((prev) =>
        prev.map((m) =>
          m.id === assistantId
            ? { ...m, content: `Sorry — ${msg}`, streaming: false }
            : m,
        ),
      );
    } finally {
      setLoading(false);
    }
  }, [input, loading]);

  return (
    <div className="app-shell">
      <div className="chat-window">
        <ChatHeader title="Invoice Creation Agent POC" />
        {apiOk === false && (
          <div className="api-banner">
            {apiError ?? "Chat API unavailable. Start the backend first."}
          </div>
        )}
        <MessageList messages={messages} loading={loading} />
        <ChatInput
          value={input}
          onChange={setInput}
          onSend={send}
          disabled={loading || apiOk === false}
          placeholder="Ask Oracle"
        />
      </div>
    </div>
  );
}
