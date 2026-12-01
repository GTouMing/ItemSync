// No cache or persistent storage. Only an already open document can sponsor a navigation.
const arrivals = new Map();
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

function ask(client) {
  return new Promise(resolve => {
    const { port1, port2 } = new MessageChannel();
    function finish(value) { clearTimeout(timer); port1.close(); resolve(value); }
    const timer = setTimeout(() => finish(null), 750);
    port1.onmessage = event => finish(event.data);
    client.postMessage('management-donor', [port2]);
  });
}

async function navigate(event) {
  const [html, donors] = await Promise.all([fetch(event.request), self.clients.matchAll({ type: 'window' })
    .then(clients => Promise.all(clients.filter(c => c.url === self.location.origin + '/' && c.frameType === 'top-level').map(ask)))]);
  if (!html.ok) return html;
  for (const [id, value] of arrivals) if (value.until <= Date.now()) arrivals.delete(id);
  for (const donor of donors.filter(Boolean)) {
    let r;
    try {
      r = await fetch('/handoff', { method: 'POST', credentials: 'omit', cache: 'no-store',
        headers: { 'X-ItemSync-Session': donor.token }, signal: AbortSignal.timeout(2000) });
    } catch { break; }
    if (!r.ok) continue;
    // resultingClientId is assigned by the browser, not supplied by the requesting page.
    arrivals.set(event.resultingClientId, { ticket: await r.text(), until: Date.now() + 10000,
      selections: new Map(donors.filter(Boolean).map(d => [d.tab, d.group])) });
    break;
  }
  return html;
}

self.addEventListener('fetch', event => {
  if (event.request.mode === 'navigate' && event.request.destination === 'document' && event.resultingClientId &&
      event.request.url === self.location.origin + '/') event.respondWith(navigate(event));
});
self.addEventListener('message', event => {
  if (event.data?.type !== 'management-arrival' || !event.ports[0]) return;
  const id = event.source.id, arrival = arrivals.get(id);
  arrivals.delete(id);
  event.ports[0].postMessage(arrival && arrival.until > Date.now() ?
    { ticket: arrival.ticket, group: arrival.selections.get(event.data.tab) ?? null } : null);
});
