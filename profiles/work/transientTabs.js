JSON.stringify({
  url: location.href,
  ready: document.readyState,
  text: document.body?.innerText || "",
})
