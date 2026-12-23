const BUCKET_URL = "https://storage.googleapis.com/<BUCKET>";
const INDEX_PATH = "/index.html";

export default {
  async fetch(request) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response("Method Not Allowed", { status: 405, headers: { Allow: "GET, HEAD" } });
    }

    const { pathname } = new URL(request.url);
    const path = pathname === "/" ? INDEX_PATH : pathname;
    const response = await fetch(BUCKET_URL + path, { method: request.method });

    if (response.status !== 404) {
      return response;
    }

    if (isFile(path)) {
      return new Response("Not Found", { status: 404 });
    }

    const index = await fetch(BUCKET_URL + INDEX_PATH, { method: request.method });
    return new Response(index.body, { status: 404, headers: index.headers });
  },
};

function isFile(path) {
  return path.split("/").pop().includes(".");
}
