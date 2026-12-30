// Dev only: awkward but believable data for layout checks, with a switch at the foot of the page. Not in builds.
import type { Content } from "./content";

const STATES = ["demo", "worst", "one", "empty"] as const;
const current = () => new URLSearchParams(location.search).get("data") ?? "demo";

export function stressContent(c: Content): Content {
  const [month, review] = c.clips as [Content["clips"][number], Content["clips"][number]];
  switch (current()) {
    case "worst":
      return {
        breakdown: { title: "Aus einem vagen Vorsatz einen kleinen Schritt machen", steps: ["Regelmäßige Benachrichtigungseinstellungen aufräumen und wiederholen", "J", "Geschwindigkeitsbegrenzungsübungen", "Abhaken"] },
        looks: c.looks && { ...c.looks, title: "Schreibtischoberflächen, Gläser und Fensteraussichten", caption: "Erledigte Ziele bringen Münzen, die du für Schreibtischoberflächen, Gläser und jahreszeitliche Fensteraussichten ausgeben kannst" },
        corner: c.corner && { ...c.corner, title: "Benachrichtigungsfreundliches Miniaturfenster", caption: `${c.corner.caption} ${c.corner.caption}` },
        price: "Kostenlos für alle",
        sha256: c.sha256,
        contact: { ...c.contact, email: "bartholomew.fitzgerald@northwind-industries-holdings.example.com" },
        version: "1.10.3-beta.2",
        size: "1,284.5 MB",
        requirements: "macOS 15.0 Sequoia oder neuer (Apple Silicon und Intel, 64-Bit)",
        hero: { ...c.hero, caption: "Hake ein Ziel ab, und sein Glücksbringer fällt in das Glas dieses Monats, wo er bis zum Versiegeln am Monatsende liegen bleibt" },
        clips: [
          // A screenshot that fails to load.
          { ...month, title: "Đặng Thị Ngọc Hân's December", caption: "Sealed", still: { ...month.still, src: "/missing.png", webp: "/missing.webp 1100w", narrow: undefined } },
          { ...review, title: "Benachrichtigungseinstellungen für Wochenziele", caption: `${review.caption} ${review.caption} ${month.caption}` },
        ],
        credits: [
          { group: "3D-Modelle und Oberflächentexturen", items: [
            { name: "Q3_board_deck_FINAL_revised_v12_approved_by_legal_edited_edited.usdz", by: "Aleksandra Wiśniewska-Kowalczyk", url: "https://example.com/", note: "CC BY 4.0, converted to USDZ" },
            { name: "J" },
            { name: "نور الهدى عبد الرحمن", by: "王秀英" },
          ] },
          { group: "Sounds", items: Array.from({ length: 40 }, (_, i) => ({ name: `Glass tink ${i + 1}`, by: "thisisaverylongusernamethatisallowed" })) },
        ],
      };
    case "one":
      return { ...c, clips: [month], looks: null, corner: null, credits: c.credits.slice(1, 2) };
    case "empty":
      return { ...c, clips: [], looks: null, corner: null, credits: [] };
    default:
      return c;
  }
}

export function StressSwitch() {
  const now = current();
  return (
    <nav aria-label="Test data" style={{ position: "fixed", bottom: 12, left: "50%", transform: "translateX(-50%)", zIndex: 40, display: "flex", padding: 2, borderRadius: 8, background: "#ddd", font: "12px system-ui", color: "#222" }}>
      {STATES.map((s) => (
        <a key={s} href={`?data=${s}`} style={{ padding: "4px 10px", borderRadius: 6, background: s === now ? "#fff" : "none" }}>{s}</a>
      ))}
    </nav>
  );
}
