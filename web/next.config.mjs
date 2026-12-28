/** @type {import('next').NextConfig} */
const nextConfig = {
  // I modelli sono immutabili: si possono tenere in cache per sempre.
  async headers() {
    return [
      {
        // Su tutto il sito: niente interpretazione del tipo di file da parte del
        // browser, e verso gli altri siti si manda solo l'origine.
        source: "/:path*",
        headers: [
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
        ],
      },
      {
        source: "/models/:path*",
        headers: [
          { key: "Cache-Control", value: "public, max-age=31536000, immutable" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        // Archivi dei dataset e app desktop: il nome contiene la revisione,
        // quindi il contenuto non cambia mai per un dato indirizzo.
        source: "/dl/:path(.*\\.(?:a3dz|zip))",
        headers: [
          { key: "Cache-Control", value: "public, max-age=31536000, immutable" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        // L'app desktop si scarica una volta e l'indirizzo resta lo stesso fra
        // una build e l'altra: niente cache perpetua, o chi riscarica dopo un
        // aggiornamento riceverebbe la copia vecchia dal proprio browser.
        source: "/dl/:path(.*\\.dmg)",
        headers: [
          { key: "Cache-Control", value: "public, max-age=3600, must-revalidate" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        // Il catalogo deve poter cambiare a ogni pubblicazione.
        source: "/dl/catalog.json",
        headers: [
          { key: "Cache-Control", value: "public, max-age=300, must-revalidate" },
          { key: "Access-Control-Allow-Origin", value: "*" },
          { key: "Content-Type", value: "application/json; charset=utf-8" },
        ],
      },
      {
        // La firma del catalogo cambia insieme al catalogo: stessa durata in cache.
        source: "/dl/catalog.json.sig",
        headers: [
          { key: "Cache-Control", value: "public, max-age=300, must-revalidate" },
          { key: "Access-Control-Allow-Origin", value: "*" },
          { key: "Content-Type", value: "text/plain; charset=utf-8" },
        ],
      },
      {
        source: "/data/:path*",
        headers: [
          { key: "Cache-Control", value: "public, max-age=86400" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        // Lo script del pannello MCP: l'indirizzo porta l'impronta del contenuto.
        source: "/mcp/:path*",
        headers: [
          { key: "Cache-Control", value: "public, max-age=31536000, immutable" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      {
        // Il pannello deve poter essere incorporato dagli assistenti AI.
        source: "/embed/:path*",
        headers: [
          { key: "Access-Control-Allow-Origin", value: "*" },
          { key: "Content-Security-Policy", value: "frame-ancestors *" },
        ],
      },
      {
        source: "/api/:path*",
        headers: [
          { key: "Access-Control-Allow-Origin", value: "*" },
          { key: "Access-Control-Allow-Methods", value: "GET, POST, OPTIONS" },
          { key: "Access-Control-Allow-Headers", value: "Content-Type, Authorization, Mcp-Session-Id" },
        ],
      },
    ];
  },
};
export default nextConfig;
