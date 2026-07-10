interface Props {
  title: string;
}

export function ChatHeader({ title }: Props) {
  return (
    <header className="chat-header">
      <div className="chat-header__title">{title}</div>
      <div className="chat-header__actions" aria-hidden="true">
        <button type="button" className="icon-btn" title="Info">
          ▲
        </button>
        <button type="button" className="icon-btn" title="Search">
          ⌕
        </button>
        <button type="button" className="icon-btn" title="Expand">
          ▢
        </button>
        <button type="button" className="icon-btn" title="Close">
          ×
        </button>
      </div>
    </header>
  );
}
