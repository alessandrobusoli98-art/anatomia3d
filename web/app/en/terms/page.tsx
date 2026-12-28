import type { Metadata } from "next";
import LegalPage from "@/components/LegalPage";
import { SITE } from "@/lib/seo";

export const metadata: Metadata = {
  title: { absolute: "Terms of use · Anatomy 3D" },
  description: "Terms of use for the Anatomy 3D atlas, data licensing and limitations of liability.",
  alternates: {
    canonical: `${SITE}/en/terms`,
    languages: { it: `${SITE}/terms`, en: `${SITE}/en/terms`, "x-default": `${SITE}/en/terms` },
  },
};

export default function Page() {
  return (
    <LegalPage
      lang="en"
      title="Terms of use"
      updated="Last updated: 27 December 2026"
      sections={[
        {
          heading: "What this service is",
          body: [
            "Anatomy 3D is a study tool for human anatomy: a three-dimensional atlas you can consult from the web, from connected AI assistants and from the apps for Mac, iPhone and iPad. Access to the site and the apps is free and requires no registration.",
          ],
        },
        {
          heading: "Medical use",
          body: [
            "The service is for teaching and reference. It is not a medical device, it provides no diagnosis, it suggests no treatment, and it must not be used to make clinical decisions about a real person. The three-dimensional model represents a reference anatomy: an individual body may differ, and anatomical variants are the rule rather than the exception. For any question about your health, consult a physician.",
          ],
        },
        {
          heading: "Origin and licence of the anatomical data",
          body: [
            "Most of the three-dimensional geometry comes from <strong>BodyParts3D</strong>, © The Database Center for Life Science (DBCLS), distributed under the <strong>Creative Commons Attribution 4.0 International</strong> licence. Nomenclature follows the <strong>Foundation Model of Anatomy</strong> (University of Washington). Anyone reusing the geometry must keep the attribution the original licence requires.",
            "Models derived from <strong>Z-Anatomy</strong> (Okubo K., Kervyn G., <a href=\"https://doi.org/10.5281/zenodo.4953712\">doi:10.5281/zenodo.4953712</a>), including our modifications and reconstructions, are distributed under the <a href=\"https://creativecommons.org/licenses/by-sa/4.0/\"><strong>Creative Commons Attribution-ShareAlike 4.0 International</strong></a> licence. They are free to download from the <a href=\"/en/open-models\">Open models</a> page, and each structure's entry states the licence of its model.",
            "The editorial text in the entries is written by us according to standard anatomical terminology and is released under Creative Commons Attribution 4.0: you may reuse it citing <em>Anatomy 3D — anatomia3d.app</em>.",
          ],
        },
        {
          heading: "What you may do",
          body: [
            "You may consult the atlas, study with it, show it in class, embed the 3D panel in a teaching page through the <code>/embed/…</code> addresses, and download the glTF models under the licence stated in the entry: CC BY 4.0 or CC BY-SA 4.0. You may connect our MCP server to the assistant of your choice.",
          ],
        },
        {
          heading: "What we ask you not to do",
          body: [
            "Do not present the service as a medical device or as a source of clinical guidance. Do not strip the data attribution. Do not hit the service with automated traffic heavy enough to degrade it for everyone else: for intensive use, write to us and we will work something out.",
          ],
        },
        {
          heading: "Apps for Mac, iPhone and iPad",
          body: [
            "The apps are free of charge, with no time limit. They work entirely on the device. On first launch they download the anatomical data archive from this site; that data carries the licences stated above, and no term of use of the apps limits the rights those licences grant over the models. The code of the apps and of the site is open source under the Apache License 2.0.",
          ],
        },
        {
          heading: "Availability and limitation of liability",
          body: [
            "The service is provided as is, with no guarantee of continuous availability. While we take care over the accuracy of the nomenclature and the text, we cannot guarantee it is free of errors; reports are welcome. To the extent permitted by law we are not liable for damages arising from use of the service, and in particular for decisions of a clinical nature.",
          ],
        },
        {
          heading: "Changes and contact",
          body: [
            "We may update these terms; the date at the top of the page marks the last revision. For reports, requests or a particular use: <a href=\"mailto:info@raiseyouraudience.com\">info@raiseyouraudience.com</a>.",
            "Service operated by Raise Your Audience, Milan, Italy. Governing law and jurisdiction: Italy.",
          ],
        },
      ]}
    />
  );
}
