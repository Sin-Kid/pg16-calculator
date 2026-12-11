# PG-16 Calculator: bill of materials (India)

* Prices were checked online in **November 2026** and are in INR. Indian hobby stores (Robocraze,
  Probots, Robu, Zbotic, ElectronicsPices) show prices **including 18 % GST** unless noted.
  Sale prices change often, and some items showed "sold out" when I checked.
* **est.** marks a price I didn't look up (common passives). These are typical Indian hobby-store
  prices.
* Shipping is extra: about ₹50–150 per store order (est.). Many stores ship free above a threshold.
  Buying everything from one or two stores saves money.

## 1. Components

### 1a. Core build (USB-powered)

| # | Ref | Qty | Part | Source (example) | Unit ₹ | Line ₹ |
|---|---|---:|---|---|---:|---:|
| 1 | – | 1 | Sipeed Tang Nano 9K (GW1NR-9) | Probots ([link](https://probots.co.in/sipeed-tang-nano-9k-fpga-development-board.html)): ₹2,999 incl. GST (₹2,541.53 + ₹457.47 GST) | 2,999 | 2,999 |
| 2 | (J3) | 1 | 1.8" ST7735 128x160 SPI TFT, red 8-pin | Robocraze ([link](https://robocraze.com/products/1-8-inch-tft-lcd-module)): ₹309 incl. GST | 309 | 309 |
| 3 | SW1–16 | 2 packs | 12x12x7.3 mm tactile switch, 10-pack | Robocraze ([link](https://robocraze.com/products/12x12x7-3mm-tactile-push-button-switch)): ₹55 / 10 incl. GST | 55 | 110 |
| 4 | caps | 2 packs | Round cap for 12x12x7.3 switch, 10-pack | Zbotic ([link](https://zbotic.in/product/12x12x7-3-mm-round-cap-for-square-tactile-switch-black-10-pcs/)): ₹23 + GST = ₹27.14 | 27.14 | 54.28 |
| 5 | J1, J2, J3, J5 | 2 | 1x40 female berg strip 2.54 mm (cut to 24 + 24 + 8 + 6) | Robocraze ([link](https://robocraze.com/products/40x1-female-berg-strip)): ₹12 incl. GST | 12 | 24 |
| 6 | JP1, JP2 | 1 | 1x40 male header strip (also spare pins for the Tang Nano if it came without) | est. | 10 | 10 |
| 7 | JP1, JP2 | 2 | 2.54 mm jumper shunt | est. | 2 | 4 |
| 8 | R1–R11 | 11 | 1/4 W resistors: 100 Ω ×4, 33 Ω ×2, 47 Ω ×1, 10 kΩ ×4 (DNP) | est. | – | 15 |
| 9 | C1–C6 | 6 | 100 nF ceramic ×3, 10 µF 16 V ×2, 47 µF 10 V ×1 | est. | – | 15 |
| 10 | D1–D16 | 16 | 1N4148 (optional, anti-ghosting) | est. (~₹1 each) | 1.25 | 20 |
| 11 | H1–H4 | 4 sets | M3 x 10 mm brass standoff + screws | est. | 15 | 60 |
| | | | | | **Core subtotal** | **₹3,620** |
| | | | | | *Core without the Tang Nano (if the lab already has one)* | *₹621* |

Alternatives:
* **Switches with caps in one pack:** 12x12x7.3 switch + round cap, 5-pack for ₹49 incl. tax,
  from ElectronicsPices ([link](https://electronicspices.com/product/12x12x7-3mm-tactile-push-button-switch-with-white-round-cap-5pcs-each)).
  Four packs cost ₹196 and replace items 3 and 4.
* **Cheapest keypad:** 6x6x5 mm tactile switches, 10-pack for ₹16 incl. GST, from Robocraze
  ([link](https://robocraze.com/products/4-pins-dip-momentary-square-tactile-push-button-switch-10-pieces-6x6x5mm)).
  Two packs cost ₹32. Use the `SW_PUSH_6mm` footprint.

### 1b. Optional battery pack (handheld use)

| # | Ref | Qty | Part | Source (example) | Unit ₹ | Line ₹ |
|---|---|---:|---|---|---:|---:|
| 12 | (J4) | 1 | 3.7 V 1000 mAh LiPo (35 x 29 x 4 mm listed) | Robocraze Witty Fox ([link](https://robocraze.com/products/witty-fox-1000mah-rechargeable-3-7v-lithium-polymer-battery)): ₹358 incl. GST (showed *sold out*) | 358 | 358 |
| 13 | U1 | 1 | TP4056 1 A Type-C charger with DW01A protection | Robocraze ([link](https://robocraze.com/products/tp4056-battery-charger-c-type-module-with-protection-1)): ₹23 incl. GST | 23 | 23 |
| 14 | U2 | 1 | MT3608 2 A boost module (set to 5.0 V) | Robocraze ([link](https://robocraze.com/products/2a-step-up-mt3608-2v-24v-dc-dc-boost-converter-module)): ₹43 incl. GST | 43 | 43 |
| 15 | SW17 | 1 | SS-12D00 SPDT slide switch | Robu ([link](https://st.robu.in/?p=1883688)): ₹1.77 incl. GST | 1.77 | 1.77 |
| 16 | D17 | 1 | 1N5819 Schottky | est. | 3 | 3 |
| 17 | J4 | 1 | JST-PH 2.0 mm 2-pin header + mating lead | est. | 10 | 10 |
| | | | | | **Battery subtotal** | **₹439** |

An 18650 cell (₹150–300, est.) plus holder (₹30–60, est.) also works with the same TP4056/MT3608
chain. It is bulkier, but you can swap the cell.

### Totals (components)

| Build | ₹ (incl. GST, before shipping) |
|---|---:|
| Core, including Tang Nano 9K | **₹3,620** |
| Core + battery option | **₹4,059** |
| Core + battery, Tang Nano already owned | ≈ ₹1,060 |

## 2. PCB fabrication estimate (2-layer, 1.6 mm, HASL, 90 x 150 mm, qty 5)

90 x 150 mm is **larger than 100 x 100 mm**, so JLCPCB's well-known "$2 for 5 boards" offer
does not apply. Get a live quote, because these figures are **estimates**:

| Fab | Board price | Shipping to India | Duties/taxes | Landed total (est.) | Time to your door |
|---|---|---|---|---|---|
| **JLCPCB** (China), https://jlcpcb.com/quote | ≈ US$5–10 for 5 pcs at this size, green (est.) | Global Standard Direct ≈ US$8–15, 7–14 days; DHL/UPS express ≈ US$25–45, 3–5 days ([zbotic guide](https://zbotic.in/how-to-order-pcb-from-jlcpcb-and-pcbway-india-cost-guide/)) | The customer pays all duties ([JLCPCB customs page](https://jlcpcb.com/help/article/Customs,-Duties-and-Taxes)): India's threshold is US$0, and KYC is needed for DHL India. PCBs (HS 8534) attract basic customs duty + 18 % IGST, adding about **35–38 %** of declared value (zbotic guide), plus a possible courier clearance fee (est. ₹0–500) | **₹1,600–3,000** at ≈ ₹85–90/US$ (est.) | ~10–20 days |
| **Lion Circuits** (Bengaluru), https://www.lioncircuits.com/pcb-fabrication | ≈ ₹500–800 for 5 pcs at 100 x 100 mm ([zbotic comparison 2026](https://zbotic.in/indian-pcb-manufacturers-compared-2026-price-quality-lead-time/)). Scaled to 135 cm²: **≈ ₹800–1,800** (est.) | domestic courier ≈ ₹100–200 (est.) | 18 % GST (check whether the quote includes it) | **₹1,000–2,300** (est.) | 3–5 working days fab + 2–4 days courier |
| **PCBPower** (Gujarat), https://www.pcbpower.com | ≈ ₹400–700 for 5 pcs at 100 x 100 mm (zbotic comparison). Scaled: **≈ ₹700–1,600** (est.) | ≈ ₹100–200 (est.) | 18 % GST | **₹900–2,000** (est.) | 3–7 working days + courier |

**Recommendation for a final-year project:** order from an **Indian fab** (Lion Circuits or
PCBPower). The landed cost is similar to or lower than JLCPCB once you add shipping and customs
on a board this size. You also avoid the KYC and customs paperwork and get the boards in about a
week, which leaves time for a rev 2. JLCPCB is the cheaper choice only if you merge orders with
classmates under 100 x 100 mm, or if you are ordering other things too. Note that the zbotic.in
sources above are a vendor's blog. Treat their numbers as rough and confirm with the fab's
instant-quote page.

### Grand total (est.)
Components ₹4,059 (core + battery, incl. Tang Nano) + PCB ₹1,000–2,300 (Indian fab) + shipping
≈ ₹200 → **≈ ₹5,300–6,600 for the first working unit**, with 4 spare PCBs. The optional
3D-printed case (≈ 60–100 g PLA) costs roughly ₹300–800 at a college or local print service
(est.).
