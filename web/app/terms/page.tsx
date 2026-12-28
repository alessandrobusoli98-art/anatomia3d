import type { Metadata } from "next";
import LegalPage from "@/components/LegalPage";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Termini di utilizzo · Anatomia 3D" },
  description: "Condizioni d'uso dell'atlante Anatomia 3D, licenze dei dati e limiti di responsabilità.",
  alternates: {
    canonical: `${SITE}/terms`,
    languages: { it: `${SITE}/terms`, en: `${SITE}/en/terms`, "x-default": `${SITE}/en/terms` },
  },
};

export default function Page() {
  return (
    <LegalPage
      lang="it"
      title="Termini di utilizzo"
      updated="Ultimo aggiornamento: 27 dicembre 2026"
      sections={[
        {
          heading: "Natura del servizio",
          body: [
            "Anatomia 3D è uno strumento di studio dell'anatomia umana: un atlante tridimensionale consultabile dal web, dagli assistenti AI collegati e dalle applicazioni per Mac, iPhone e iPad. L'accesso al sito e alle applicazioni è gratuito e non richiede registrazione.",
          ],
        },
        {
          heading: "Uso medico",
          body: [
            "Il servizio ha finalità didattiche e di riferimento. Non è un dispositivo medico, non fornisce diagnosi, non suggerisce terapie e non va usato per prendere decisioni cliniche su una persona reale. Il modello tridimensionale rappresenta un'anatomia di riferimento: la conformazione di un singolo individuo può differire, e le varianti anatomiche sono la regola, non l'eccezione. Per qualsiasi questione sulla tua salute rivolgiti a un medico.",
          ],
        },
        {
          heading: "Origine e licenza dei dati anatomici",
          body: [
            "Gran parte della geometria tridimensionale proviene da <strong>BodyParts3D</strong>, © The Database Center for Life Science (DBCLS), distribuita con licenza <strong>Creative Commons Attribuzione 4.0 Internazionale</strong>. La nomenclatura segue la <strong>Foundation Model of Anatomy</strong> (University of Washington). Chi riutilizza le geometrie è tenuto a mantenere l'attribuzione richiesta dalla licenza originale.",
            "I modelli derivati da <strong>Z-Anatomy</strong> (Okubo K., Kervyn G., <a href=\"https://doi.org/10.5281/zenodo.4953712\">doi:10.5281/zenodo.4953712</a>), comprese le nostre modifiche e ricostruzioni, sono distribuiti con licenza <a href=\"https://creativecommons.org/licenses/by-sa/4.0/\"><strong>Creative Commons Attribuzione – Condividi allo stesso modo 4.0 Internazionale</strong></a>. Sono in download libero nella pagina <a href=\"/open-models\">Modelli liberi</a>, e la scheda di ogni struttura indica la licenza del suo modello.",
            "I testi redazionali delle schede sono scritti da noi secondo la terminologia anatomica standard e sono rilasciati con licenza Creative Commons Attribuzione 4.0: puoi riprenderli citando <em>Anatomia 3D — anatomia3d.app</em>.",
          ],
        },
        {
          heading: "Cosa puoi fare",
          body: [
            "Puoi consultare l'atlante, usarlo per studiare, mostrarlo a lezione, incorporare il pannello 3D in una pagina didattica tramite gli indirizzi <code>/embed/…</code> e scaricare i modelli glTF nel rispetto della licenza indicata nella scheda: CC BY 4.0 oppure CC BY-SA 4.0. Puoi collegare il nostro server MCP all'assistente che preferisci.",
          ],
        },
        {
          heading: "Cosa chiediamo di non fare",
          body: [
            "Non presentare il servizio come un dispositivo medico o come fonte di indicazioni cliniche. Non rimuovere l'attribuzione dei dati. Non interrogare il servizio con traffico automatizzato tale da degradarne il funzionamento per gli altri: per un uso intensivo scrivici e troviamo una soluzione.",
          ],
        },
        {
          heading: "Applicazioni per Mac, iPhone e iPad",
          body: [
            "Le applicazioni sono gratuite e senza limiti di tempo. Lavorano interamente in locale. Al primo avvio scaricano da questo sito l'archivio dei dati anatomici; le licenze di quei dati sono quelle indicate sopra, e nessuna condizione d'uso delle applicazioni limita i diritti che esse concedono sui modelli. Il codice delle applicazioni e del sito è open source, con licenza Apache 2.0.",
          ],
        },
        {
          heading: "Disponibilità e limiti di responsabilità",
          body: [
            "Il servizio è fornito così com'è, senza garanzia di disponibilità continua. Pur curando l'accuratezza della nomenclatura e dei testi, non possiamo garantire che siano privi di errori: segnalazioni benvenute. Nei limiti consentiti dalla legge non rispondiamo dei danni derivanti dall'uso del servizio, e in particolare di decisioni di natura clinica.",
          ],
        },
        {
          heading: "Modifiche e contatti",
          body: [
            "Possiamo aggiornare questi termini; la data in testa alla pagina indica l'ultima revisione. Per segnalazioni, richieste o un uso particolare: <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
            "Servizio gestito da Raise Your Audience, Milano. Foro competente e legge applicabile: Italia.",
          ],
        },
      ]}
    />
  );
}
