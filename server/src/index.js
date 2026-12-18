// Cloudflare Worker entry: the API in src/app.js, on the D1 database bound as DB.
import { handle } from "./app.js";

export default {
  async fetch(request, env) {
    return handle(request, env, env.DB);
  },
};
