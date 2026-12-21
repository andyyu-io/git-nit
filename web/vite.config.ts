import { defineConfig } from "vite";
import solid from "vite-plugin-solid";

// In development, run `git nit serve` and set GIT_NIT_URL to the url it
// prints. The server refuses requests whose Origin isn't its own, so the
// proxy drops the Origin the browser sends to the dev server.
const backend = process.env.GIT_NIT_URL;

export default defineConfig({
  plugins: [solid()],
  server: backend
    ? {
        proxy: {
          "/api": {
            target: backend,
            changeOrigin: true,
            configure: (proxy) =>
              proxy.on("proxyReq", (req) => req.removeHeader("origin")),
          },
        },
      }
    : {},
  build: {
    target: "es2022",
    // web-tree-sitter's Emscripten glue calls eval on purpose
    rolldownOptions: {
      onwarn: (warning, warn) => {
        if (warning.code !== "EVAL") warn(warning);
      },
    },
  },
  worker: { format: "es" },
});
