import type { Metadata } from "next";
import LegalPage from "@/components/LegalPage";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Informativa sulla privacy · Anatomia 3D" },
  description: "Quali dati tratta Anatomia 3D: nessun account, nessun profilo, nessun dato sanitario.",
  alternates: {
    canonical: `${SITE}/privacy`,
    languages: { it: `${SITE}/privacy`, en: `${SITE}/en/privacy`, "x-default": `${SITE}/en/privacy` },
  },
};

export default function Page() {
  return (
    <LegalPage
      lang="it"
      title="Informativa sulla privacy"
      updated="Ultimo aggiornamento: 29 ottobre 2026"
      sections={[
        {
          heading: "In breve",
          body: [
            "Anatomia 3D non richiede un account, non usa cookie di profilazione, non mostra pubblicità e non vende dati a nessuno. Il sito funziona senza sapere chi sei.",
          ],
        },
        {
          heading: "Dati trattati dal sito",
          body: [
            "Le pagine, i modelli 3D e le immagini sono file statici serviti da Vercel. Il nostro fornitore di hosting registra, per ragioni tecniche e di sicurezza, i dati tipici di una richiesta web: indirizzo IP, data e ora, pagina richiesta, tipo di browser. Questi registri servono a far funzionare il servizio e a difenderlo da abusi, non vengono usati per profilare nessuno e non li incrociamo con altre informazioni.",
            "Non usiamo strumenti di analisi del traffico, non impostiamo cookie di terze parti e non inseriamo pixel di tracciamento.",
          ],
        },
        {
          heading: "Ricerche anatomiche",
          body: [
            "Quando usi il campo di ricerca, il testo che scrivi viene inviato al nostro servizio per trovare la struttura corrispondente. Non lo conserviamo in forma riconducibile a te e non costruiamo cronologie di ricerca.",
          ],
        },
        {
          heading: "Server MCP per gli assistenti AI",
          body: [
            "Se colleghi il nostro endpoint <code>/api/mcp</code> a un assistente, questo ci invia il termine anatomico da cercare e l'identificativo della struttura da mostrare. Riceviamo solo quello: non riceviamo la tua conversazione, né il tuo nome, né alcuna informazione sul tuo stato di salute.",
          ],
        },
        {
          heading: "App per Mac, iPhone e iPad",
          body: [
            "L'applicazione lavora interamente sul dispositivo. I dataset anatomici, le annotazioni, i segnalibri e le viste salvate restano in locale; nulla viene inviato a noi o a terzi. L'app non richiede connessione dopo l'installazione dei dati.",
          ],
        },
        {
          heading: "Dati particolari",
          body: [
            "Non trattiamo dati sanitari. Il modello anatomico è un dataset scientifico anonimo di riferimento, non appartiene a una persona identificabile e non ha alcun rapporto con chi consulta il sito.",
          ],
        },
        {
          heading: "Conservazione e diritti",
          body: [
            "I registri tecnici dell'hosting sono conservati per il tempo necessario alla sicurezza del servizio e poi eliminati. Poiché non creiamo profili né archivi di utenti, non disponiamo di dati personali da esportare o cancellare su richiesta. Per qualsiasi domanda puoi scrivere a <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
          ],
        },
        {
          heading: "Titolare",
          body: [
            "Raise Your Audience, Milano. Contatto: <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
          ],
        },
      ]}
    />
  );
}
