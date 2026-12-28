import type { Metadata } from "next";

/** Le pagine inglesi hanno titolo e lingua propri. */
export const metadata: Metadata = {
  title: {
    default: "Anatomy 3D — interactive human anatomy atlas",
    template: "%s · Anatomy 3D",
  },
};

export default function EnglishLayout({ children }: { children: React.ReactNode }) {
  return <div lang="en">{children}</div>;
}
