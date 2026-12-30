// SPDX-License-Identifier: MPL-2.0
// Installed only in geckoview.js, in the trusted parent window. No webpage
// message listeners, general-purpose script evaluation or network requests.
function installMiniChatPanel(host, browser, dispatchers) {
  if (!/^MiniChat(GPT|Gemini|Google)-[0-9A-Fa-f]{32}$/.test(host.name)) return;
  const channel = dispatchers.byName("chat-" + host.name);
  const provider = host.name.startsWith("MiniChatGemini-")
    ? "gemini"
    : host.name.startsWith("MiniChatGoogle-")
      ? "google"
      : "chatGPT";
  const event = "MiniChat:Surface";
  const listener = {
    onEvent(name, data, callback) {
      if (name !== event || !callback) return;
      const read = async () => {
        const top = browser.browsingContext.currentWindowGlobal;
        const actor = top?.getActor("GeckoViewContent");
        if (!actor) return null;
        const result = await actor.sendQuery(event, {
          provider, path: data?.path, enabled: data?.enabled === true,
          list: data?.list === true, history: data?.history === true,
          hash: typeof data?.hash === "string" ? data.hash : ""
        });
        return top === browser.browsingContext.currentWindowGlobal && Array.isArray(result?.rows) ? result : null;
      };
      read().then(result => callback.onSuccess(JSON.stringify(result)), () => callback.onSuccess("null"));
    }
  };
  channel.registerListener(listener, [event]);
  host.addEventListener("unload", () => channel.unregisterListener(listener, [event]), { once: true });
}
