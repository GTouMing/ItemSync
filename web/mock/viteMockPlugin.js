/**
 * Vite 开发服务器与预览服务器的 mock API 中间件插件。
 *
 * 仅拦截 `/api/` 前缀的请求并转交给 `createMockApi()`；其余静态资源、Vue 模块和 HMR 请求直接放行。
 * 这样默认 `npm run dev` 演示模式的所有操作都会在浏览器 Network 面板中产生真实 fetch 请求与 JSON 响应。
 */

import { createMockApi } from './mockApi.ts';

/** 把 Node 的 IncomingMessage 请求体完整读成字符串，供标准 Request 构造使用。 */
async function readRequestBody(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(typeof chunk === 'string' ? Buffer.from(chunk) : chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}

/** 把 Node 的请求头对象转换为 Fetch API 的 Headers 实例。 */
function toFetchHeaders(nodeHeaders) {
  const headers = new Headers();
  for (const [key, value] of Object.entries(nodeHeaders)) {
    if (Array.isArray(value)) {
      headers.set(key, value.join(', '));
    } else if (typeof value === 'string') {
      headers.set(key, value);
    }
  }
  return headers;
}

/**
 * 创建 Vite 插件实例。
 *
 * 开发与预览服务器共享同一份内存 mock 状态；插件在服务器启动时初始化，测试构建时不会被调用。
 */
export function mockApiPlugin() {
  const handleMockApi = createMockApi();

  const middleware = async (req, res, next) => {
    const url = req.url ?? '';
    if (!url.startsWith('/api/')) {
      next();
      return;
    }

    try {
      const method = req.method || 'GET';
      const body = method === 'GET' || method === 'HEAD' ? undefined : await readRequestBody(req);
      const request = new Request(`http://localhost${url}`, {
        method,
        headers: toFetchHeaders(req.headers),
        body,
      });
      const response = await handleMockApi(request);
      res.statusCode = response.status;
      response.headers.forEach((value, key) => res.setHeader(key, value));
      res.end(Buffer.from(await response.arrayBuffer()));
    } catch (error) {
      // 兜底错误也返回 JSON，避免开发环境出现 HTML 错误页干扰前端解析。
      res.statusCode = 500;
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.end(
        JSON.stringify({ error: error instanceof Error ? error.message : 'mock API 处理失败' })
      );
    }
  };

  return {
    name: 'itemsync-mock-api',
    configureServer(server) {
      server.middlewares.use(middleware);
    },
    configurePreviewServer(server) {
      server.middlewares.use(middleware);
    },
  };
}
