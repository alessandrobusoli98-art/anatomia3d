import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  metadataBase: new URL(process.env.NEXT_PUBLIC_SITE_URL ?? "https://anatomia3d.app"),
  title: {
    default: "Anatomia 3D — atlante anatomico interattivo",
    template: "%s · Anatomia 3D",
  },
  description:
    "Atlante anatomico tridimensionale: 2.655 strutture separate e selezionabili, tendini e impronte di inserzione compresi, con nome italiano, latino e inglese, origine, inserzione, innervazione e vascolarizzazione.",
  icons: { icon: "/icon-192.png", apple: "/apple-touch-icon.png" },
  openGraph: {
    type: "website",
    siteName: "Anatomia 3D",
    locale: "it_IT",
    alternateLocale: "en_GB",
  },
  alternates: {
    languages: {
      it: "/",
      en: "/en",
      "x-default": "/en",
    },
  },
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="it">
      <body>{children}</body>
    </html>
  );
}
