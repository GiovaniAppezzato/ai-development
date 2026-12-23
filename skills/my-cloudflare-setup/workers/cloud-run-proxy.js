const ORIGIN_HOST = "<SERVICO>-<NUMERO_DO_PROJETO>.<REGIAO>.run.app";

export default {
  async fetch(request) {
    const publicUrl = new URL(request.url);
    const originUrl = new URL(request.url);
    originUrl.hostname = ORIGIN_HOST;

    const headers = new Headers(request.headers);
    headers.set("X-Forwarded-Host", publicUrl.hostname);
    headers.set("X-Forwarded-Proto", "https");

    const response = await fetch(originUrl, {
      method: request.method,
      headers,
      body: request.body,
      redirect: "manual",
    });

    const location = response.headers.get("Location");

    if (!location?.includes(ORIGIN_HOST)) {
      return response;
    }

    const rewritten = new Response(response.body, response);
    rewritten.headers.set("Location", location.replace(ORIGIN_HOST, publicUrl.hostname));
    return rewritten;
  },
};
