import { stageUrls } from "@/lib/models";
import LandingView from "@/components/LandingView";
import { loadIndex, loadMeta, loadSystems } from "@/lib/data";

export default function Page() {
  const meta = loadMeta() as unknown as { structures: number; attribution: string; dataset: string; license: string };
  const featured = loadIndex().filter((e) => (e as unknown as { ce?: number }).ce === 1).slice(0, 12);
  return <LandingView stage={stageUrls()} lang="it" meta={meta} systems={loadSystems()} featured={featured} />;
}
