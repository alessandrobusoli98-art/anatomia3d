# Anatomia 3D — sito e pannello per gli assistenti AI

Visualizzatore web dell'atlante Anatomy 3D Pro. Serve tre scopi:

1. **Pagine pubbliche per ogni struttura** (`/s/FMA24474`), con nomenclatura
   italiana, latina e inglese, scheda anatomica, dati strutturati schema.org e
   immagine di anteprima: è così che i motori di ricerca e gli assistenti AI
   trovano e citano una struttura.
2. **Pannello incorporabile** (`/embed/FMA24474`): il modello 3D interattivo da
   mostrare dentro una conversazione o un'altra pagina.
3. **Endpoint MCP** (`/api/mcp`): gli assistenti che lo collegano possono
   cercare una struttura, leggerne la scheda e aprire il pannello 3D in linea.

## Dati

Generati dall'app con:

```bash
a3dtool export-web --out web/public --lod 1
```

Produce `public/models/<FMA>.glb` (una struttura per file), `public/data/s/<FMA>.json`
(le schede), `public/data/index.json` (indice di ricerca) e i contesti a basso
dettaglio in `public/models/context/`. Le anteprime in `public/preview/` si
generano con `a3dtool render`.

## Sviluppo

```bash
npm install
npm run dev
```

## Collegare l'endpoint MCP

| Assistente | Dove |
|---|---|
| Claude (desktop e web) | Impostazioni → Connettori → Aggiungi connettore personalizzato → `https://<dominio>/api/mcp` |
| ChatGPT | Impostazioni → Connettori → MCP → stesso indirizzo |
| Claude Code | `claude mcp add --transport http anatomia3d https://<dominio>/api/mcp` |

Strumenti esposti: `cerca_struttura_anatomica`, `scheda_struttura_anatomica`,
`mostra_pannello_3d`.
