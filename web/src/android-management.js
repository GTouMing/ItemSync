// Android 原生桥：页面请求经 WebView 消息通道转给原生层，超过时限即判失败。
const requestTimeout = 12000;

export function androidManagement(target, lifecycle) {
  let port, nextId = 0;
  const pending = new Map();

  function receive({ data }) {
    if (typeof data !== 'string') return;
    let message;
    try { message = JSON.parse(data); } catch { return; }
    if (!message || typeof message !== 'object') return;
    if (['background', 'foreground', 'locked', 'back'].includes(message.event)) {
      lifecycle(message.event);
      return;
    }
    const request = pending.get(message.id);
    if (!request) return;
    try {
      const { status, body } = message;
      if (!Number.isInteger(status) || status < 200 || status > 599) throw new SyntaxError();
      request.resolve(new Response(body == null || status === 204 ? null :
        typeof body === 'string' ? body : JSON.stringify(body), { status }));
    } catch (error) { request.reject(error); }
  }

  function connect(event) {
    if (event.data !== 'itemsync-management' || event.ports.length !== 1) return;
    target.removeEventListener('message', connect);
    port = event.ports[0];
    port.onmessage = receive;
    for (const request of pending.values()) request.send();
  }

  target.addEventListener('message', connect);
  return {
    request(path, token, body) {
      const id = ++nextId;
      return new Promise((resolve, reject) => {
        function settle(complete, value) {
          clearTimeout(timer);
          pending.delete(id);
          complete(value);
        }
        const request = {
          send() {
            try { port.postMessage(JSON.stringify({ id, path, token, body })); }
            catch (error) { request.reject(error); }
          },
          resolve: value => settle(resolve, value),
          reject: error => settle(reject, error)
        };
        const timer = setTimeout(() => request.reject(new DOMException('Management request timed out', 'TimeoutError')), requestTimeout);
        pending.set(id, request);
        if (port) request.send();
      });
    },
    close() {
      target.removeEventListener('message', connect);
      port?.close();
      for (const request of pending.values()) request.reject(new DOMException('Management page closed', 'AbortError'));
    }
  };
}
