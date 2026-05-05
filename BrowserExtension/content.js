const AUTOMATOWL_ENDPOINT = "http://127.0.0.1:17777/browser-event";

function cssPath(element) {
  if (!element || element.nodeType !== Node.ELEMENT_NODE) return "";
  const parts = [];
  let node = element;
  while (node && node.nodeType === Node.ELEMENT_NODE && parts.length < 5) {
    let part = node.nodeName.toLowerCase();
    if (node.id) {
      part += `#${node.id}`;
      parts.unshift(part);
      break;
    }
    const testId = node.getAttribute("data-testid") || node.getAttribute("aria-label");
    if (testId) {
      part += `[${testId.slice(0, 40)}]`;
    }
    parts.unshift(part);
    node = node.parentElement;
  }
  return parts.join(" > ");
}

function visibleText(element) {
  const text = element?.innerText || element?.value || element?.getAttribute?.("aria-label") || "";
  return text.replace(/\s+/g, " ").trim().slice(0, 240);
}

function send(eventType, element, extra = {}) {
  const payload = {
    eventType,
    url: location.href,
    title: document.title,
    tagName: element?.tagName || null,
    selector: cssPath(element),
    text: visibleText(element),
    fieldName: element?.name || element?.id || null,
    valuePreview: typeof element?.value === "string" ? element.value.slice(0, 120) : null,
    timestamp: Date.now() / 1000,
    ...extra
  };

  fetch(AUTOMATOWL_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
    keepalive: true
  }).catch(() => {});
}

let lastUrl = location.href;
send("page_view", document.body);

document.addEventListener("click", (event) => {
  send("click", event.target);
}, true);

document.addEventListener("submit", (event) => {
  send("form_submit", event.target);
}, true);

document.addEventListener("change", (event) => {
  const target = event.target;
  if (target && ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName)) {
    send("field_change", target);
  }
}, true);

setInterval(() => {
  if (location.href !== lastUrl) {
    lastUrl = location.href;
    send("navigation", document.body);
  }
}, 1000);
