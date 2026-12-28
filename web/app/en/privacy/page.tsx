import type { Metadata } from "next";
import LegalPage from "@/components/LegalPage";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Privacy policy · Anatomy 3D" },
  description: "What Anatomy 3D processes: no accounts, no profiling, no health data.",
  alternates: {
    canonical: `${SITE}/en/privacy`,
    languages: { it: `${SITE}/privacy`, en: `${SITE}/en/privacy`, "x-default": `${SITE}/en/privacy` },
  },
};

export default function Page() {
  return (
    <LegalPage
      lang="en"
      title="Privacy policy"
      updated="Last updated: 29 October 2026"
      sections={[
        {
          heading: "In short",
          body: [
            "Anatomy 3D requires no account, uses no profiling cookies, shows no advertising and sells data to no one. The site works without knowing who you are.",
          ],
        },
        {
          heading: "Data processed by the website",
          body: [
            "Pages, 3D models and images are static files served by Vercel. For technical and security reasons our hosting provider records the data typical of any web request: IP address, date and time, requested page, browser type. These logs keep the service running and protect it from abuse; they are not used to profile anyone and are not combined with other information.",
            "We use no traffic analytics, set no third-party cookies and embed no tracking pixels.",
          ],
        },
        {
          heading: "Anatomical searches",
          body: [
            "When you use the search field, the text you type is sent to our service to find the matching structure. We do not retain it in a form linked to you and we build no search history.",
          ],
        },
        {
          heading: "MCP server for AI assistants",
          body: [
            "If you connect our <code>/api/mcp</code> endpoint to an assistant, it sends us the anatomical term to search and the identifier of the structure to display. That is all we receive: not your conversation, not your name, and no information about your health.",
          ],
        },
        {
          heading: "Apps for Mac, iPhone and iPad",
          body: [
            "The application works entirely on the device. Anatomical datasets, notes, bookmarks and saved views stay local; nothing is sent to us or to third parties. The app needs no connection once the data is installed.",
          ],
        },
        {
          heading: "Special categories of data",
          body: [
            "We process no health data. The anatomical model is an anonymous scientific reference dataset; it does not belong to an identifiable person and bears no relation to whoever consults the site.",
          ],
        },
        {
          heading: "Retention and rights",
          body: [
            "Technical hosting logs are kept only as long as needed for service security, then deleted. Because we create no profiles and keep no user records, we hold no personal data to export or erase on request. For any question write to <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
          ],
        },
        {
          heading: "Controller",
          body: [
            "Raise Your Audience, Milan, Italy. Contact: <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
          ],
        },
      ]}
    />
  );
}
