import fs from "node:fs";
import path from "node:path";

export type CatalogEntry = {
  id: string;
  displayName: string;
  version: string;
  archive: string;
  archiveBytes: number;
  installedBytes: number;
  sha256: string;
  structureCount: number;
  triangleCount: number;
  license: string;
  attribution: string;
  sourceURL: string;
  notes: string;
};

export type AppRelease = {
  version: string;
  build: string;
  download: string;
  bytes: number;
  minimumSystem: string;
  notes: string;
};

export type Catalog = {
  formatVersion: number;
  datasets: CatalogEntry[];
  macApp?: AppRelease;
};

/** Il catalogo pubblicato è la sola fonte dei numeri mostrati nella pagina. */
export function loadCatalog(): Catalog {
  const file = path.join(process.cwd(), "public", "dl", "catalog.json");
  return JSON.parse(fs.readFileSync(file, "utf8")) as Catalog;
}

export function megabytes(bytes: number): string {
  return `${Math.round(bytes / 1_048_576)} MB`;
}
