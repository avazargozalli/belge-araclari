#!/usr/bin/env python3
"""Writes fixtures/ornek-xfa-form.pdf: a small dynamic XFA form with made-up data.

Like real dynamic forms, the PDF itself holds a single "please wait" page; the form (two pages
once its rows are laid out) lives in the XFA template and datasets. Run: python3 make_xfa_fixture.py
"""
import os
import zlib

ROWS = 46

TEMPLATE = f"""<template xmlns="http://www.xfa.org/schema/xfa-template/3.3/">
<subform name="form1" layout="tb" locale="tr_TR">
<pageSet><pageArea name="Sayfa" id="Sayfa">
<contentArea x="20mm" y="20mm" w="170mm" h="245mm"/>
<medium stock="a4" short="210mm" long="297mm"/>
<draw name="AltBilgi" x="20mm" y="275mm" w="110mm" h="8mm"><ui><textEdit/></ui><value><text>Örnek Kurum - Örnek Başvuru Formu</text></value><font typeface="Arial" size="8pt"/></draw>
</pageArea></pageSet>
<subform name="govde" w="170mm" layout="tb">
<draw name="Baslik" w="170mm" h="14mm"><ui><textEdit/></ui><value><text>ÖRNEK BAŞVURU FORMU</text></value><font typeface="Arial" size="16pt" weight="bold"/><para hAlign="center"/></draw>
<field name="adSoyad" w="170mm" h="10mm"><ui><textEdit><border><edge/></border></textEdit></ui><caption placement="left" reserve="45mm"><value><text>Adı Soyadı</text></value><font typeface="Arial" size="10pt"/></caption><font typeface="Arial" size="10pt"/><margin topInset="1mm" bottomInset="1mm"/><bind match="dataRef" ref="$.adSoyad"/></field>
<field name="konu" w="170mm" h="10mm"><ui><textEdit><border><edge/></border></textEdit></ui><caption placement="left" reserve="45mm"><value><text>Konu</text></value><font typeface="Arial" size="10pt"/></caption><font typeface="Arial" size="10pt"/><margin topInset="1mm" bottomInset="1mm"/><bind match="dataRef" ref="$.konu"/></field>
<field name="aciklama" w="170mm" h="30mm"><ui><textEdit multiLine="1"><border><edge/></border></textEdit></ui><caption placement="top" reserve="6mm"><value><text>Açıklama</text></value><font typeface="Arial" size="10pt"/></caption><font typeface="Arial" size="10pt"/><margin topInset="1mm" bottomInset="1mm"/><bind match="dataRef" ref="$.aciklama"/></field>
<subform name="ekler" w="170mm" layout="tb"><margin topInset="4mm"/>
<draw name="EklerBaslik" w="170mm" h="8mm"><ui><textEdit/></ui><value><text>Ekler</text></value><font typeface="Arial" size="11pt" weight="bold"/></draw>
<subform name="satir" w="170mm" layout="lr-tb"><occur min="1" max="-1"/>
<field name="sira" w="20mm" h="7mm"><ui><textEdit><border><edge/></border></textEdit></ui><font typeface="Arial" size="9pt"/><bind match="dataRef" ref="$.sira"/></field>
<field name="belge" w="150mm" h="7mm"><ui><textEdit><border><edge/></border></textEdit></ui><font typeface="Arial" size="9pt"/><bind match="dataRef" ref="$.belge"/></field>
<bind match="dataRef" ref="$.satir[*]"/>
</subform>
</subform>
</subform>
</subform>
</template>"""

DATA = ("<xfa:datasets xmlns:xfa=\"http://www.xfa.org/schema/xfa-data/1.0/\"><xfa:data><form1>"
        "<adSoyad>Örnek Kişi</adSoyad><konu>Deneme başvurusu</konu>"
        "<aciklama>Bu form gerçek veri içermez. Türkçe karakterler: ğüşıöç ĞÜŞİÖÇ.</aciklama>"
        + "".join(f"<satir><sira>{i}</sira><belge>EK-{i}: Örnek belge satırı</belge></satir>" for i in range(1, ROWS + 1))
        + "</form1></xfa:data></xfa:datasets>")

CONFIG = ("<config xmlns=\"http://www.xfa.org/schema/xci/3.0/\"><present><pdf><version>1.7</version>"
          "</pdf></present></config>")


def build() -> bytes:
    objects = []

    def add(body: bytes) -> int:
        objects.append(body)
        return len(objects)

    def stream(data: bytes) -> bytes:
        packed = zlib.compress(data)
        return b"<< /Length %d /Filter /FlateDecode >>\nstream\n" % len(packed) + packed + b"\nendstream"

    packets = [
        ("preamble", "<xdp:xdp xmlns:xdp=\"http://ns.adobe.com/xdp/\">"),
        ("config", CONFIG),
        ("template", TEMPLATE),
        ("datasets", DATA),
        ("postamble", "</xdp:xdp>"),
    ]
    refs = []
    for name, text in packets:
        refs.append((name, add(stream(text.encode("utf-8")))))
    font = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    content = add(stream(b"BT /F1 12 Tf 72 720 Td (Please wait... / Lutfen bekleyin...) Tj ET"))
    page_id = len(objects) + 1
    pages_id = page_id + 1
    add(b"<< /Type /Page /Parent %d 0 R /MediaBox [0 0 595 842] /Contents %d 0 R /Resources << /Font << /F1 %d 0 R >> >> >>" % (pages_id, content, font))
    add(b"<< /Type /Pages /Kids [%d 0 R] /Count 1 >>" % page_id)
    xfa = b" ".join(b"(%s) %d 0 R" % (name.encode(), ref) for name, ref in refs)
    catalog = add(b"<< /Type /Catalog /Pages %d 0 R /NeedsRendering true /AcroForm << /Fields [] /XFA [%s] >> >>" % (pages_id, xfa))

    out = bytearray(b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    start = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        out += b"%010d 00000 n \n" % offset
    out += b"trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, catalog, start)
    return bytes(out)


if __name__ == "__main__":
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "ornek-xfa-form.pdf")
    with open(path, "wb") as f:
        f.write(build())
    print(path, os.path.getsize(path), "bytes")
