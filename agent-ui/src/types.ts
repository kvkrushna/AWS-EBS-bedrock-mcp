export type ChatRole = "user" | "assistant";

export interface ChatMessage {
  id: string;
  role: ChatRole;
  content: string;
  streaming?: boolean;
}

export interface StreamEvent {
  type: "meta" | "delta" | "done" | "error";
  text?: string;
  message?: string;
  session_id?: string;
}
