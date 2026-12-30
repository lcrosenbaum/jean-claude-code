// @relation(REQ-TERM-003, scope=file)
// @relation(REQ-TERM-005, scope=file)
// OpenCode plugin adapter updating terminal tab status via agent-tab.
// Strictly fail-open: errors never interrupt OpenCode execution.

import { execFile } from "node:child_process";

const AGENT_TAB_BIN = "@AGENT_TAB_BIN@";

function setTabStatus(state) {
  const normalized = state === "working" ? "working" : "waiting";
  try {
    execFile(AGENT_TAB_BIN, ["set-status", normalized], { timeout: 2000 }, () => {
      // Fail open: ignore errors (e.g., missing TTY).
    });
  } catch {
    // Fail open.
  }
}

function setTabTopic(rawTitle) {
  const title = String(rawTitle ?? "").replace(/[\u0000-\u001f\u007f]/g, " ").trim();
  if (!title || /^new session\b/i.test(title) || /^untitled\b/i.test(title)) {
    return;
  }
  try {
    execFile(AGENT_TAB_BIN, ["set-topic", title], { timeout: 2000 }, () => {
      // Fail open: ignore errors (e.g., missing TTY).
    });
  } catch {
    // Fail open.
  }
}

function handleSessionStatus(event) {
  const raw =
    event?.status?.type ??
    event?.status ??
    event?.properties?.status?.type ??
    event?.properties?.status ??
    "";
  const value = String(raw).toLowerCase();
  if (value === "busy" || value === "working" || value === "running" || value === "retry") {
    setTabStatus("working");
  } else if (value === "idle" || value === "waiting" || value === "stopped" || value === "done") {
    setTabStatus("waiting");
  }
}

function registerEvents(on) {
  const unsubs = [];
  unsubs.push(on("session.status", handleSessionStatus));
  unsubs.push(on("session.idle", () => setTabStatus("waiting")));
  unsubs.push(
    on("session.updated", (event) => {
      const title =
        event?.info?.title ??
        event?.properties?.info?.title ??
        event?.title ??
        "";
      setTabTopic(title);
    }),
  );
  // REQ-TERM-002: permission prompts share the single waiting symbol.
  unsubs.push(on("permission.asked", () => setTabStatus("waiting")));
  unsubs.push(on("permission.updated", () => setTabStatus("waiting")));
  return () => {
    for (const unsub of unsubs) {
      if (typeof unsub === "function") {
        try {
          unsub();
        } catch {
          // Ignore cleanup errors.
        }
      }
    }
  };
}

export default {
  id: "jcc-tab-title",
  setup(ctx) {
    const on = ctx?.data?.on;
    if (typeof on === "function") {
      return registerEvents((eventName, handler) => on.call(ctx.data, eventName, handler));
    }
    return undefined;
  },
};
