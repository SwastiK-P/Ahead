# Golden Hour — iPadOS App Plan
*PS-01 · Golden-Hour Ambulance Routing & Hospital Pre-Alert · Mumbai Edition*

> **The idea in one line:** send the patient to the hospital that will treat them soonest, not the one that is closest, and make sure the hospital team is ready before the ambulance arrives.

Working name: **Golden Hour** (other options: *Kshan*, *Sanjeevani Route*, *Prana*).
Target: **iPadOS 27**, Xcode 27.3, SwiftUI with Liquid Glass and Swift 6.

---

## 1. Problem reframed (what we optimise)

Most apps rank hospitals by distance. We rank them by **expected time until the patient gets the treatment they need**:

```
Expected time-to-treatment  =  Drive ETA (realistic, Mumbai-aware)
                             +  Door-to-treatment delay at that hospital (load, team on site?)
                             +  P(not ready on arrival) × cost of a re-transfer
```

Every design decision follows from this. One honest number per hospital lets us explain *why* a hospital 4 km farther away is the better choice. That explanation answers the problem statement's core question.

---

## 2. One app, four roles

A single universal iPad app. The role is picked at login, or with a role switcher in demo mode. In the demo, **Stage Manager runs the Crew and Hospital windows side by side**, so judges watch a pre-alert leave the ambulance and land in the ER live.

| Role | Where the iPad is | Job |
|---|---|---|
| **Ambulance Crew** | Mounted in the ambulance cabin | Record the case in 3 taps, get ranked hospitals, navigate, send the pre-alert |
| **Dispatch Console** | 108 or private-operator control room | See the whole city: calls, units, hospital readiness, monsoon layer; assign destination |
| **Hospital ER Board** | ER nurse station / casualty desk | See incoming patients with countdowns; accept or divert; **update readiness in 10 seconds** (this is our live feed for hospitals with no IT integration) |
| **Family** (link / App Clip) | Relative's phone | Destination, ETA and status only. No clinical data. |

---

## 3. Hospital matching engine (the core IP)

### 3.1 Stage 1 — Hard capability filter (condition → requirements)
A **Capability Catalog** (data, not code) maps each emergency to what a hospital must have:

| Condition | Must have | Time-critical window |
|---|---|---|
| STEMI / cardiac | 24×7 cath lab, interventional cardiologist on duty, ICCU bed | Door-to-balloon ≤ 90 min |
| Stroke | 24×7 CT, thrombolysis capability, neurologist; thrombectomy preferred | Onset-to-needle ≤ 4.5 h |
| Major trauma | Trauma team, OT free, blood bank, CT; neurosurgeon if head injury | Golden hour |
| Obstetric emergency | OBGYN on duty, OT, blood bank, NICU (if preterm) | PPH: minutes |
| Paediatric critical | PICU / NICU, paediatrician | — |
| Burns | Burns unit (e.g. National Burns Centre, Airoli; Masina burns ward) | — |
| Poisoning / snakebite | Anti-snake venom stock, ICU, ventilator | — |
| Respiratory failure | Ventilator + ICU bed | — |

Hospitals that fail the filter are **not hidden**. They are shown greyed out with the reason, for example *"Nearest (2.1 km) — no cath lab after 8 pm"*. This makes the "ready, not nearest" point visible in the demo.

### 3.2 Stage 2 — Scoring
For each candidate *h*:

```
score(h) = ETA_p75(h)                          // pessimistic-ish drive time (see §5)
         + D2T(h)                               // door-to-treatment delay from current ER load
         + (1 − R(h)) × RetransferPenalty       // risk it is not ready when we arrive
         + soft factors (patient's scheme / insurance, govt vs private preference, crew override history)
```

- **R(h), readiness confidence** = reported availability × a **freshness decay** `e^(−age/τ)` (τ ≈ 20 min for beds, 60 min for specialist rosters). A report from 3 minutes ago counts; one from 4 hours ago barely does.
- **Hospitals with no live feed** use a **historical prior** (typical occupancy by weekday and hour) and get a lower confidence cap, plus an "Unverified" badge and a **one-tap "Call to confirm"** button for the dispatcher.
- **Crowd signal:** if a crew reports *"arrived, turned away"*, that hospital's R drops sharply for that capability until the hospital updates.
- **Soft factors:** MJPJAY / PM-JAY empanelment (cashless for eligible patients), government or private preference. These only break ties and never override clinical fit.

### 3.3 Output: top 3 with "Why"
Every recommendation carries a plain-language reason:
> **Nanavati, Vile Parle · 14–19 min** · Cath lab free · Cardiologist on duty (updated 3 min ago) · 2 ICCU beds
> *Why not Cooper (8 min)? No cath lab team after 10 pm. Why not Kokilaben? Cath lab busy, next free ~35 min.*

### 3.4 Continuous re-evaluation in transit
The engine re-runs every 30 s, and on any readiness or traffic change. If a much better option appears (threshold, for example saving more than 5 min or a large readiness drop), the crew sees a **suggestion banner**. **It never switches on its own.** The crew taps *Switch* or *Keep*.

---

## 4. Live readiness data: tiers and fallbacks

| Tier | Source | Realistic in Mumbai? | In our build |
|---|---|---|---|
| **T1** | Hospital HIS / FHIR integration (ABDM Health Facility Registry IDs as the common key) | Large private chains, over time | Documented API schema |
| **T2** | **Our Hospital ER Board app**: one-tap steppers and toggles, prompted at every shift handover | Yes, works anywhere with an iPad or phone | **Built** |
| **T3** | BMC public bed dashboard (announced 2026 for civic hospitals: general, ICU and speciality beds) | Partial; status unconfirmed | Adapter stub |
| **T4** | Historical priors + crew crowd-signals | Always available | **Built (simulated history)** |

**Simulated feed** for the round: a `ReadinessFeed` JSON schema (below), driven by a simulation engine with realistic day/night rhythms, such as cath labs closing at night in smaller hospitals and evening trauma peaks.

```json
{
  "hospitalId": "HFR-MH-KEM-001",
  "timestamp": "2026-12-16T21:04:00+05:30",
  "source": "T2_manual",
  "beds": { "icu": {"free": 2, "total": 40}, "iccu": {"free": 1}, "picu": {"free": 0}, "nicu": {"free": 3}, "general": {"free": 18} },
  "equipment": { "ventilator": {"free": 3}, "ct": "up", "cathLab": "busy", "cathLabFreeAt": "2026-12-16T21:40:00+05:30" },
  "onDuty": { "interventionalCardiology": true, "neurosurgery": true, "neurology": false, "obgyn": true, "trauma": true, "paediatrics": true },
  "bloodBank": { "O-": 2, "O+": 14, "A+": 9, "B+": 11, "AB+": 3 },
  "erLoad": "high",
  "diverting": false
}
```

---

## 5. Routing & ETA, Mumbai-aware

### 5.1 Base routing: Apple MapKit
- `MKDirections` with `requestsAlternateRoutes = true` and `departureDate = now` returns up to 3 routes per hospital with traffic-aware ETA where Apple has data.
- **Apple Maps was rebuilt for India in Nov 2026**, adding Look Around street imagery (including Mumbai), lane guidance and better turn-by-turn. We use this directly.
- **Apple Maps handoff:** `MKMapItem.openInMaps(launchOptions: [.directionsModeDriving])` sends the route to the Maps app in one tap. We **also** have an in-app navigation view (built from `MKRoute.steps` with spoken guidance via `AVSpeechSynthesizer`), so pre-alert status and the golden-hour clock stay on screen.

### 5.2 Mumbai correction layer (our own)
Apple's traffic coverage in India is not guaranteed, so we put our own calibrated model on top:

1. **Corridor time-of-day profiles**: speed multipliers per hour and weekday for WEH, EEH, LBS Marg, JVLR, SCLR, Sion–Panvel, S.V. Road, Coastal Road, Bandra–Worli Sea Link, Eastern Freeway and **Atal Setu** (key for Navi Mumbai hospitals). The ETA is shown as a **range (p50–p90)**, never a single falsely precise number.
2. **Monsoon flood layer**: chronic waterlogging spots as polygons: Hindmata (Parel), Gandhi Market / King's Circle, Sion, Milan Subway, **Andheri Subway** (floods 25–30 times a monsoon per BMC), Kurla/LBS, Chunabhatti, Masjid Bunder, below the JJ flyover, Wadala, Dadar TT, Malad subway, Khar subway and others. BMC reports about 400–500 flood-prone spots, so this is an expandable dataset.
3. **Flood activation logic**: a spot turns *Active* when **IMD rainfall alert ≥ orange AND (high tide ≥ 4.5 m within ±2 h OR rainfall > 50 mm/h)**, or when a crew or dispatcher manually marks it flooded.
4. **Flood-aware route choice**: MapKit has **no "avoid area" API**, so we (a) score each alternate polyline for intersection with active flood polygons and choose the cleanest, and (b) if all routes cross a flood, **re-route through a safe waypoint** (two-leg directions). *Phase 2 option:* a self-hosted **OSRM/GraphHopper** server with custom avoid-polygons for exact control.
5. **Connectivity dead zones**: Coastal Road tunnel, Eastern Freeway tunnel and subways are marked so the app *expects* to lose signal there (see §8).

---

## 6. Pre-alert workflow

```
Case created ─▶ Destination chosen ─▶ PRE-ALERT #1 (instant)
                                          │
              Hospital board rings ◀──────┘
              ER taps ACCEPT ──▶ crew sees "Team assembling ✓"
              (no ACK in 90 s ──▶ auto-escalate: dispatcher call prompt + next-best hospital suggested)
                                          │
Updates sent: on any vital-sign change, every 2 min, and at ETA 10 / 5 / 2 min
                                          │
Arrival ─▶ Handover summary (ATMIST) ─▶ case closed, PHI auto-purged per retention policy
```

**Payload: ATMIST** (the standard ambulance handover format), **minimised**:
- **A**ge band and sex (not name) · **T**ime of onset · **M**echanism / chief complaint · **I**njuries / findings · **S**igns: HR, BP, SpO₂, RR, GCS, glucose, ECG snapshot flag · **T**reatment given
- **Resource asks**: "Activate cath lab", "O-neg × 2 units", "Neurosurgery to ER", "NICU cot"
- ETA range, plus the ER entrance the ambulance will use

**If the hospital diverts or has no capacity on arrival:** one tap re-ranks from the ambulance's *current* position. The new hospital receives the full case history immediately, and the original hospital's readiness is flagged. If the patient must be stabilised and transferred, the next hospital is pre-alerted *before* the ambulance leaves.

---

## 7. Privacy & safety

**Privacy (DPDP Act 2023 + DPDP Rules 2025)**
- Lawful basis: the Act's *legitimate use* for responding to a medical emergency involving a threat to life. Consent capture must never delay care.
- **Data minimisation**: no name, phone or address leaves the ambulance unless the hospital needs it for registration on arrival.
- Role-based access: crews see their case, a hospital sees only cases sent to it, the family sees destination and ETA.
- Encrypted in transit (TLS) and at rest (iOS Data Protection), with audit logs.
- Retention: clinical payload purged from devices X hours after handover (configurable); only anonymised metrics kept for analytics.
- Family link: random token that expires at handover and contains no clinical data.

**Safety**
- Decision support only: every recommendation has **Override** one tap away; overrides are logged with an optional reason.
- **Never blocks the ambulance**: the "Go" path works with cached data in under 2 s, even fully offline.
- Explainability: the "Why" text is shown for every rank.
- Unverified data is always labelled as such.

---

## 8. Reliability: offline-first

- **Local store (SwiftData)**: hospital catalog, capability catalog, last readiness snapshot, flood layer, corridor profiles. The app works with no network.
- **Outbox pattern**: pre-alerts and updates queue locally and sync when the network returns. The UI shows *"Queued — will send when signal returns (tunnel ahead)"*.
- **Fallback channel**: if the network is down for more than 60 s, an SMS pre-alert (compact ATMIST) is offered. The crew taps send, as iOS requires.
- **Route caching**: the chosen route and its steps are cached at departure; GPS continues offline and the position is snapped to the cached polyline.
- **Connectivity pill** is always visible: Online · Degraded · Offline (queued 2).

---

## 9. Scalability to other cities: "City Packs"

The matching logic never mentions Mumbai. Everything city-specific is a **City Pack** (JSON):
`hospitals.json` · `capabilities.json` (shared nationally) · `corridors.json` (time-of-day profiles) · `hazards.json` (flood, closures) · `agencies.json` (108, private, police control numbers).
Adding Pune, Delhi or Bengaluru means adding a pack, with no code change. This directly answers the Scalability constraint.

---

## 10. Technical architecture

```
┌──────────────────────── iPad app (SwiftUI, iPadOS 27) ────────────────────────┐
│  Feature modules: CrewMode · DispatchMode · HospitalMode · FamilyShare           │
│  ──────────────────────────────────────────────────────────────────────────────  │
│  MatchingEngine   RoutingService      PreAlertService     ReadinessStore          │
│  (pure Swift,     (MapKit +           (Outbox, ATMIST,    (SwiftData, freshness   │
│   unit-tested)     Mumbai layer)       ACK/escalation)     decay, priors)         │
│  ──────────────────────────────────────────────────────────────────────────────  │
│  SyncLayer: WebSocket (online) · MultipeerConnectivity (demo, no internet) · SMS  │
└──────────────────────────────────────────────────────────────────────────────────┘
                     │                                   ▲
                     ▼                                   │
┌────────────── Backend (Phase 2; simulated in-app for the round) ────────────────┐
│  Case service · Readiness ingestion (T1 FHIR / T2 app / T3 BMC adapter)           │
│  Simulation engine · Hazard service (IMD alerts + tide tables) · Audit log        │
│  Swift (Vapor) or Supabase · Postgres + PostGIS · optional OSRM for avoid-areas   │
└──────────────────────────────────────────────────────────────────────────────────┘
```

**Apple frameworks used**
- **SwiftUI + Liquid Glass**, `NavigationSplitView`, multi-window / Stage Manager
- **MapKit for SwiftUI**: `Map`, `MapPolyline`, `MapPolygon`, `Annotation`, `MapCamera`, `LookAroundPreview`, `MKDirections`, `MKMapItem.openInMaps`
- **CoreLocation**: live position and heading of the ambulance
- **SwiftData**: offline store · **Observation** (`@Observable`) for state
- **Swift Charts**: readiness trends, city capacity heatmap, ETA distribution
- **ActivityKit**: Live Activity on the hospital iPad Lock Screen ("STEMI · 6 min out")
- **App Intents / Siri**: "Start a stroke case", "Mark cath lab busy"
- **MultipeerConnectivity**: three iPads (crew, ER, dispatch) talk with no internet, so the demo is reliable on stage
- **AVSpeechSynthesizer** for voice guidance and **Speech** for dictating notes

**Decision for the round:** run everything **in-app** (simulation engine + Multipeer sync). No server needed and no demo-day dependency risk. Document the backend as Phase 2.

---

## 11. UI / UX design

### 11.1 Design language
- **Theme:** "Night Operations". Deep graphite and near-black backgrounds with **Liquid Glass** panels floating over a full-bleed map.
- **Brand colour:** **Golden amber** (#D4A62A-ish, matching the problem-statement branding) for the golden-hour clock and primary actions.
- **Status semantics (used everywhere, consistently):** Ready = emerald · Limited = amber · Not ready / diverting = crimson · Unverified = slate grey with a dashed outline · Monsoon / flood = electric blue.
- **Type:** SF Pro Display for headings, **SF Pro Rounded with monospaced digits** for all timers and ETAs so they don't jitter, SF Symbols 7 with variable colour for bed and vitals meters.
- **Motion:** `matchedGeometryEffect` from hospital card to detail, `PhaseAnimator` pulse on critical items, `KeyframeAnimator` moving the ambulance smoothly along the polyline, number roll-over (`contentTransition(.numericText())`) on ETAs.
- **Glanceability:** crew screens use **60 pt+ touch targets** for gloved, moving-vehicle use, high contrast, and only 3 numbers that matter at a time.
- Large-iPad landscape first, portrait supported, Dynamic Type and VoiceOver labels throughout.

### 11.2 Signature element: the Golden Hour Ring
A circular 60-minute ring around the case timer, starting at incident time. Segments are coloured by phase: call → dispatch → on scene → transport → door. It sits on every crew screen and in the hospital card. Anyone can see at a glance how much of the golden hour is left.

### 11.3 Crew mode screens
**C1 · New Case (3 taps)**
- Grid of large glass tiles with SF Symbols: Cardiac · Stroke · Major Trauma · Obstetric · Paediatric · Burns · Respiratory · Poisoning/Snakebite · Other
- Quick modifiers: age band · conscious Y/N · heavy bleeding · pregnant
- Optional vitals keypad, which can be filled in later during transit

**C2 · Recommendations** (split: map 60 % | cards 40 %)
- Map: candidate routes drawn with gradient polylines; hospital markers as **capsules with a readiness ring**; active flood polygons pulsing blue; your ambulance with a heading cone.
- Right column: top 3 **Hospital Cards**: name and area, **ETA range** in large rounded digits, readiness chips (Cath lab ✓ · Cardio on duty ✓ · ICCU 1), freshness badge ("3 min ago"), "Why" line, **Look Around thumbnail of the casualty entrance**.
- Below: greyed *"Nearest but not ready"* cards with the reason.
- Primary button: **Go to Nanavati, send pre-alert** (golden). Secondary: Choose another · Override.

**C3 · En-route Navigation**
- Full-screen 3D map (`.standard(elevation: .realistic)`), camera following the ambulance's heading.
- Top glass HUD: next manoeuvre arrow, distance, street name (from `MKRoute.steps`).
- Left rail: **pre-alert timeline**: Sent ✓ → Seen ✓ → Accepted ✓ → Team at bay ✓.
- Bottom bar: Golden Hour Ring · ETA range · connectivity pill · **Open in Apple Maps** · Update vitals.
- Reroute or better-option banners slide in from the top and never auto-act.

**C4 · Arrival & Handover**
- Look Around of the ER entrance and the bay number assigned by the hospital.
- Auto-composed ATMIST summary card, hospital signs off with a tap, case closes.

### 11.4 Dispatch mode
- 3-column `NavigationSplitView`: **Call queue** | **City map** (all units, hospitals coloured by readiness, monsoon layer) | **Case detail** (recommendation + assign).
- **City Readiness Matrix**: a Swift Charts heatmap, hospitals × capabilities, coloured by availability and fading with staleness. The control room can see at once that eastern suburbs have no free cath lab.
- **Monsoon Mode** toggle: flood polygons, IMD alert level, **tide chart for today** (high-tide windows shaded).
- **What-if time slider**: drag to "Tuesday 7 pm, heavy rain" and watch ETAs and rankings change. This is the judging-demo moment.

### 11.5 Hospital ER Board
- **Incoming board**: big cards per incoming patient: condition icon, ETA countdown, vitals sparkline (Swift Charts), resource asks highlighted ("ACTIVATE CATH LAB"). Accept / Divert (with reason).
- **10-second readiness editor**: steppers for ICU / ICCU / NICU / PICU / ventilators, blood by group, toggles for on-duty specialists, cath lab / CT / OT status. A **shift-handover prompt** keeps the data fresh.
- Live Activity and an audible chime for new pre-alerts.

### 11.6 Family share
A share-sheet link or App Clip card: patient's destination hospital, ETA, a map, and "the hospital has been notified". The hospital's address and helpline are included. No clinical details.

### 11.7 Assets
- **SF Symbols 7** for all icons (medical: `heart.text.clipboard`, `brain.head.profile`, `cross.case`, `lungs`, `drop`, `bed.double`, `waveform.path.ecg`, and so on). They are consistent, free, and scale with Dynamic Type.
- **Custom app icon**: golden-amber ring with an ambulance or cross glyph, made with Icon Composer for the layered Liquid Glass icon.
- **Look Around imagery** gives real photographic context for Mumbai hospitals at no extra asset cost.
- Optional: one hero illustration or 3D render for the onboarding and title slide.

---

## 12. Mumbai hospital seed data
Locations come from OpenStreetMap / MCGM / OpenCity datasets (**real**). Capabilities are verified from public hospital websites where possible. **Readiness is simulated.** Seed list, about 35 hospitals:

- **South / Central (civic & state):** KEM (Parel) · LTMG Sion · BYL Nair (Mumbai Central) · JJ (Byculla) · St George's (CSMT) · GT · Cama & Albless (women) · Wadia children's & maternity (Parel) · Masina (burns, Byculla)
- **South / Central (private):** Bombay Hospital · Jaslok · Breach Candy · H.N. Reliance (Girgaon) · Saifee · Wockhardt (Mumbai Central) · Gleneagles (Parel) · Hinduja (Mahim)
- **Western suburbs:** Cooper (Vile Parle) · HBT Trauma Care Centre (Jogeshwari) · Bhabha (Bandra) · Shatabdi (Kandivali) · Lilavati · Holy Family (Bandra) · Asian Heart Institute (BKC) · Nanavati (Vile Parle) · Kokilaben (Andheri) · SevenHills (Marol)
- **Eastern suburbs:** Rajawadi (Ghatkopar) · Bhabha (Kurla) · M.T. Agarwal (Mulund) · Fortis (Mulund) · Hiranandani (Powai) · Shatabdi (Govandi)
- **Thane / Navi Mumbai:** Jupiter (Thane) · CSM Hospital Kalwa · MGM (Vashi) · Apollo (CBD Belapur) · DY Patil (Nerul) · National Burns Centre (Airoli)

This spread shows the problem statement's point: specialist capacity is concentrated in the south and centre, so eastern-suburb and Navi Mumbai cases benefit most.

---

## 13. Real vs simulated (the round requires us to state this)

| Data | Status | Source |
|---|---|---|
| Hospital names, locations, ward | **Real** | OSM, MCGM portal, OpenCity Mumbai hospitals dataset |
| Hospital capabilities (has cath lab, trauma centre, …) | **Real where verifiable**, otherwise marked assumed | Hospital websites, NABH listings |
| Live beds / specialists / blood | **Simulated** | Our documented `ReadinessFeed` schema + simulator |
| Road network, routes, base ETA | **Real** | Apple MapKit |
| Corridor time-of-day multipliers | **Simulated, calibrated** | Assumed profiles, to be calibrated with real trip data |
| Flood spots | **Real locations** | BMC chronic flood-spot reporting |
| Flood activation (rain/tide) | **Simulated trigger** | Logic built for IMD alerts + published tide tables |
| Ambulances, calls, patients | **Simulated** | Scenario engine |

---

## 14. Build plan

**Phase 0 — Foundation (day 1)**
Xcode project, module layout, design system (colours, type, glass components, Golden Hour Ring), City Pack JSON loading, seed hospital data.

**Phase 1 — Brain (days 2–3)**
`MatchingEngine` (capability filter, scoring, freshness decay, explanations) with unit tests. `RoutingService` (MKDirections alternates, corridor multipliers, flood-polygon scoring, waypoint re-route). Readiness simulator.

**Phase 2 — Crew mode (days 3–5)**
C1–C4 screens, live map, in-app navigation HUD, Apple Maps handoff, Look Around cards, outbox and offline behaviour.

**Phase 3 — Hospital & Dispatch (days 5–7)**
ER Board, readiness editor, Accept/Divert, Live Activity. Dispatch three-column console, readiness heatmap, monsoon mode, what-if slider. Multipeer sync between iPads.

**Phase 4 — Polish & demo (days 7–8)**
Animations, scripted demo scenarios (below), screenshots and screen recordings for the PPT, accessibility pass.

**Scripted demo scenarios**
1. *"Ready, not nearest"*: 58-year-old STEMI in Ghatkopar at 11 pm. The nearest hospital has no night cath lab, so the app picks the second-nearest and explains why.
2. *"Monsoon evening"*: trauma near Hindmata, July, 7 pm, heavy rain + high tide. The flood layer activates and the route avoids Hindmata and Andheri Subway.
3. *"Diversion mid-route"*: the ER marks its CT down. The crew gets a better-option banner, taps Switch, and the new hospital is pre-alerted instantly.
4. *"Tunnel"*: connectivity drops on the Coastal Road. The update queues, then sends on exit.

---

## 15. PPT deck mapped to the rubric (30 marks)

| # | Slide | Rubric criterion |
|---|---|---|
| 1 | Title + one-line idea + team | Presentation |
| 2 | Mumbai problem: redirections, congestion corridors, monsoon, south/central concentration, no shared readiness view | Problem understanding |
| 3 | Users & pain points (crew, dispatch, hospital, family) | Problem understanding |
| 4 | Solution overview: "time-to-treatment, not distance" | Innovation |
| 5 | Matching engine: filter → score → explain (formula + example) | Innovation |
| 6 | Architecture & data flow | Technical |
| 7 | Readiness data tiers T1–T4 + fallbacks + schema | Technical / Feasibility |
| 8 | Mumbai routing: corridors, monsoon flood + tide logic, Apple Maps | Technical / Innovation |
| 9 | Pre-alert workflow (ATMIST, ACK, escalation, diversion) | Innovation |
| 10 | UI showcase: 4–6 screenshots from the iPad app | Presentation |
| 11 | Reliability (offline-first), privacy (DPDP), safety (decision support) | Feasibility |
| 12 | Scalability: City Packs + rollout path (BMC hospitals → 108 → private chains) | Feasibility |
| 13 | Impact metrics (minutes saved, redirections avoided) + SDG 3 / 9 / 11 / 17 | Impact |
| 14 | Real vs simulated data + build plan / roadmap | Technical |

---

## 16. Open questions for the team
1. **Hackathon timeline:** how many days until the PPT deadline? This decides whether we build the full prototype or a polished Crew + Hospital slice.
2. **Devices:** how many iPads are available for the demo (1 with Stage Manager, or 2–3 with Multipeer)?
3. **Apple Developer account** (needed for Live Activities on device and for an App Clip)?
4. **Official PPT template:** we will need it before making slides.

## 17. Sources consulted
- BMC flood hotspots: [FPJ – Hindmata/Sion/Wadala 2025](https://www.freepressjournal.in/mumbai/mumbai-monsoon-2025-bmc-chief-bhushan-gagrani-inspects-flood-prone-areas-after-hindmata-sion-wadala-hit-by-waterlogging), [FPJ – Andheri Subway](https://www.freepressjournal.in/mumbai/mumbai-bmc-says-600-crore-flood-control-plan-may-only-halve-waterlogging-at-andheri-subway-permanent-fix-elusive), [Mumbai Live – flood-prone spots](https://www.mumbailive.com/en/civic/mumbai-see-10-rise-in-flood-prone-spots-to-498-in-a-year-92004)
- 108 / MEMS: [Machine Maker – new 10-year MEMS contract](https://themachinemaker.com/news/sumeet-ssg-bvg-maharashtra-ems-pvt-ltd-signs-10-year-agreement-with-maharashtra-government-to-launch-statewide-emergency-medical-services/), [Indian Pharma Post – 1,756 ambulances](https://www.indianpharmapost.com/healthcare/lite/maharashtra-mems-108-gets-1756-new-ambulances-as-sumeet-ssg-partners-pinnacle-19632)
- BMC bed dashboard: [Mumbai Live](https://www.mumbailive.com/en/civic/bmc-to-launch-real-time-bed-availability-dashboard-as-mumbai-civic-hospitals-undergo-major-digital-and-infrastructure-upgrade-92327), [Medical Dialogues](https://medicaldialogues.in/amp/state-news/maharashtra/mumbai-bmc-to-launch-real-time-bed-availability-dashboard-streamline-procurement-168414)
- Green corridor via Atal Setu: [Mumbai Live](https://www.mumbailive.com/en/civic/mumbai-traffic-police-create-fastest-green-corridor-for-heart-transplant-via-atal-setu-92749)
- Apple Maps India (Nov 2026): [MacRumors](https://macrumors.com/2026/11/18/apple-rolls-out-all-new-maps-across-india), [iClarified](https://www.iclarified.com/103635/apple-maps-adds-look-around-and-bilingual-labels-in-india)
- MapKit for SwiftUI: [Apple docs](https://developer.apple.com/documentation/mapkit/mapkit-for-swiftui)
- Hospital data: [OpenCity – Mumbai hospitals list](https://data.opencity.in/dataset/mumbai-city-public-health-centres-maps/resource/8d1c157e-9cee-4bae-a434-f1e6319edf32), [ABDM Health Facility Registry](https://facility.abdm.gov.in)
