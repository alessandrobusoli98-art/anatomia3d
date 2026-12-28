/**
 * Verifica del dominio richiesta da OpenAI per pubblicare l'app nella
 * directory di ChatGPT: il portale genera un token e lo cerca, come testo
 * semplice, a questo indirizzo sull'host del server MCP.
 *
 * Il token si imposta come variabile d'ambiente del progetto Vercel
 * (`OPENAI_APPS_CHALLENGE`), senza toccare il codice:
 *
 *   vercel env add OPENAI_APPS_CHALLENGE production
 *
 * Finché non è impostata, l'indirizzo risponde 404 come qualsiasi altro
 * percorso inesistente, invece di servire una stringa vuota che il
 * verificatore leggerebbe come token sbagliato.
 */
export const dynamic = "force-dynamic";

export function GET() {
  const token = process.env.OPENAI_APPS_CHALLENGE?.trim();
  if (!token) {
    return new Response("Not found", { status: 404 });
  }
  return new Response(token, {
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}
