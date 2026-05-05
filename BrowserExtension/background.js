chrome.runtime.onInstalled.addListener(() => {
  chrome.action?.setTitle?.({ title: "Automatowl Local Capture" });
});
