#!/usr/bin/env python3
"""Print-ready chip-marking stickers: "PG-16 by Pavan-G".
A4 PDF at true scale (print at 100% / "Actual size" on sticker paper).
Sizes:
  A  10 x 10 mm  - fits exactly on the GW1NR-9 QFN88 FPGA chip of the Tang Nano 9K
  B  24 x 16 mm  - larger chip-style label (module shield / PCB)
  C  44 x 16 mm  - DIP-style long label (like an ADC0808 top marking), for the case or PCB
"""
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import mm
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
import os

HERE = os.path.dirname(os.path.abspath(__file__))
pdfmetrics.registerFont(TTFont("Mono", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"))
pdfmetrics.registerFont(TTFont("MonoB", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"))

BODY = (0.10, 0.10, 0.11)          # chip epoxy black
ETCH = (0.70, 0.70, 0.68)          # laser-etched grey
DATE = "2647"                      # date code: year 2026, week 47
LOT  = "PG-0001"

def logo(c, x, y, s):
    """Small 'PG' monogram in a chip outline (stands in for a maker logo)."""
    c.setStrokeColorRGB(*ETCH); c.setFillColorRGB(*ETCH); c.setLineWidth(s * 0.07)
    c.rect(x, y, s, s, stroke=1, fill=0)
    for i in range(3):                                   # tiny pins
        p = y + s * (0.2 + 0.3 * i)
        c.line(x - s * 0.18, p, x, p); c.line(x + s, p, x + s * 1.18, p)
    c.setFont("MonoB", s * 0.55); c.drawCentredString(x + s / 2, y + s * 0.28, "PG")

def chip(c, x, y, w, h, kind):
    c.setFillColorRGB(*BODY); c.setStrokeColorRGB(0.6, 0.6, 0.6); c.setLineWidth(0.15)
    r = 0.6 * mm if kind != "dip" else 0.4 * mm
    c.roundRect(x, y, w, h, r, stroke=1, fill=1)         # thin cut line
    c.setFillColorRGB(*ETCH)
    if kind == "qfn":                                    # 10 x 10 mm
        c.circle(x + 1.2 * mm, y + h - 1.2 * mm, 0.45 * mm, stroke=0, fill=1)    # pin-1 dot
        c.setFont("MonoB", 2.4 * mm); c.drawCentredString(x + w / 2, y + 5.5 * mm, "PG-16")
        c.setFont("Mono", 1.25 * mm); c.drawCentredString(x + w / 2, y + 3.6 * mm, "by Pavan-G")
        c.setFont("Mono", 1.05 * mm); c.drawCentredString(x + w / 2, y + 1.6 * mm, DATE + " CPU16")
    elif kind == "big":                                  # 24 x 16 mm
        c.circle(x + 1.8 * mm, y + h - 1.8 * mm, 0.7 * mm, stroke=0, fill=1)
        logo(c, x + 3.2 * mm, y + h - 6.4 * mm, 3.6 * mm)
        c.setFont("MonoB", 3.8 * mm); c.drawString(x + 8.6 * mm, y + h - 6.0 * mm, "PG-16")
        c.setFont("Mono", 2.2 * mm); c.drawCentredString(x + w / 2, y + 5.4 * mm, "by Pavan-G")
        c.setFont("Mono", 1.6 * mm); c.drawCentredString(x + w / 2, y + 2.2 * mm, f"{DATE}  {LOT}")
    else:                                                # 44 x 16 mm, DIP style
        c.setFillColorRGB(0.05, 0.05, 0.05)              # pin-1 notch (half circle)
        c.wedge(x - 2.0 * mm, y + h / 2 - 2.0 * mm, x + 2.0 * mm, y + h / 2 + 2.0 * mm, -90, 180, stroke=0, fill=1)
        c.setFillColorRGB(0.16, 0.16, 0.17)
        c.circle(x + w - 4.0 * mm, y + h - 4.0 * mm, 1.6 * mm, stroke=0, fill=1)  # moulded dimple
        c.setFillColorRGB(*ETCH)
        logo(c, x + 5.0 * mm, y + h - 7.4 * mm, 4.0 * mm)
        c.setFont("MonoB", 3.8 * mm); c.drawString(x + 11.0 * mm, y + h - 7.0 * mm, f"PG{DATE}")
        c.setFont("MonoB", 4.4 * mm); c.drawString(x + 5.0 * mm, y + 3.0 * mm, "PG-16")
        c.setFont("Mono", 2.3 * mm); c.drawString(x + 20.0 * mm, y + 3.2 * mm, "by Pavan-G")

def sheet(path):
    c = canvas.Canvas(path, pagesize=A4)
    W, H = A4
    c.setTitle("PG-16 by Pavan-G - chip stickers")
    c.setFont("Mono", 9); c.setFillColorRGB(0, 0, 0)
    c.drawString(15 * mm, H - 15 * mm, "PG-16 by Pavan-G  -  chip-marking stickers")
    c.setFont("Mono", 7)
    c.drawString(15 * mm, H - 20 * mm, "Print at 100% / Actual size on A4 vinyl sticker paper. Check the 50 mm ruler before cutting.")
    # 50 mm ruler to verify print scale
    y0 = H - 30 * mm; c.setLineWidth(0.3)
    c.line(15 * mm, y0, 65 * mm, y0)
    for i in range(0, 51, 5):
        t = 2.5 * mm if i % 10 == 0 else 1.3 * mm
        c.line((15 + i) * mm, y0, (15 + i) * mm, y0 + t)
    c.drawString(67 * mm, y0 - 1, "50 mm")
    # A: 10 x 10 mm, 6 x 3 copies
    c.drawString(15 * mm, H - 40 * mm, "A  10 x 10 mm  - on the Tang Nano 9K FPGA chip (GW1NR-9, QN88 = 10 x 10 mm)")
    for r in range(3):
        for k in range(6):
            chip(c, (15 + k * 14) * mm, H - (56 + r * 14) * mm, 10 * mm, 10 * mm, "qfn")
    # B: 24 x 16 mm, 3 x 2 copies
    c.setFillColorRGB(0, 0, 0); c.setFont("Mono", 7)
    c.drawString(15 * mm, H - 92 * mm, "B  24 x 16 mm  - larger chip label")
    for r in range(2):
        for k in range(3):
            chip(c, (15 + k * 30) * mm, H - (112 + r * 22) * mm, 24 * mm, 16 * mm, "big")
    # C: 44 x 16 mm, 2 x 3 copies
    c.setFillColorRGB(0, 0, 0); c.setFont("Mono", 7)
    c.drawString(15 * mm, H - 145 * mm, "C  44 x 16 mm  - DIP-style label (case / PCB)")
    for r in range(3):
        for k in range(2):
            chip(c, (17 + k * 52) * mm, H - (165 + r * 22) * mm, 44 * mm, 16 * mm, "dip")
    c.showPage(); c.save()

out = os.path.join(HERE, "pg16_pavan-g_stickers.pdf")
sheet(out)
print("wrote", out)
