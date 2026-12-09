// @ts-check
// Optional path prefix when served behind a reverse proxy, e.g. URL_PREFIX=/seatsurfing.
// Must match the server's URL_PREFIX. Baked into the static build.
const urlPrefix = (process.env.URL_PREFIX || "").replace(/\/+$/, "");
if (urlPrefix && !/^\/[A-Za-z0-9._~\-\/]+$/.test(urlPrefix)) {
  throw new Error(`Invalid URL_PREFIX "${urlPrefix}": must start with "/"`);
}

const nextConfig = {
  distDir: "build",
  trailingSlash: true,
  output: "export",
  reactStrictMode: true,
  basePath: urlPrefix + "/ui",
  env: {
    NEXT_PUBLIC_URL_PREFIX: urlPrefix,
  },
};

module.exports = nextConfig;
