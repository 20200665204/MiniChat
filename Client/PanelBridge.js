// SPDX-License-Identifier: MPL-2.0
// Installed only in geckoview.js, in the trusted parent window. No webpage
// message listeners, general-purpose script evaluation or network requests.
function installMiniChatPanel(host, browser, dispatchers) {
  if (!/^MiniChat(GPT|Gemini)-[0-9A-Fa-f]{32}$/.test(host.name)) return;
  const channel = dispatchers.byName("chat-" + host.name);
  const provider = host.name.startsWith("MiniChatGemini-") ? "gemini" : "chatGPT";
  const event = "MiniChat:Surface";
  const listener = {
    onEvent(name, data, callback) {
      if (name !== event || !callback) return;
      const read = async () => {
        const top = browser.browsingContext.currentWindowGlobal;
        const actor = top?.getActor("GeckoViewContent");
        if (!actor) return [];
        const rows = await actor.sendQuery(event, {
          provider, enabled: data?.enabled === true,
          list: data?.list === true, history: data?.history === true
        });
        return top === browser.browsingContext.currentWindowGlobal && Array.isArray(rows) ? rows : [];
      };
      read().then(rows => callback.onSuccess(JSON.stringify(rows)), () => callback.onSuccess("[]"));
    }
  };
  channel.registerListener(listener, [event]);
  host.addEventListener("unload", () => channel.unregisterListener(listener, [event]), { once: true });
}
