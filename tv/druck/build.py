# Builds the print sizes of the instruction page into this folder: python tv/druck/build.py
# Needs Edge, Pillow (pip install pillow) and tv/fernbedienung.png (the remote photo, not in the repo).
import subprocess, os
from PIL import Image
tv = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); edge = r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
src = open(tv + '/Anleitung.html', encoding='utf-8').read()
two = '''<footer>
  <div><h2>Kein Bild?</h2><p>Kurz warten. Sonst einen Sender weiter und wieder zurück.</p></div>
  <div><h2>Verlaufen?</h2><p>Mehrmals kurz „Schließen“ drücken. Das führt immer zurück.</p></div>
'''
for name, w, h in [('10x15', 100, 150), ('13x18', 130, 180), ('15x20', 150, 200), ('20x30', 200, 300), ('A5', 148, 210), ('Letter', 215.9, 279.4)]:
    z = w / 210; units = h / z
    css = f'html {{ background: #fff; }} body {{ zoom: {z:.4f}; height: {units - 2:.1f}mm; overflow: hidden; }}\n'
    s = src
    if w < 180 or units < 297:   # small paper or short page: two big cards instead of four
        css += 'footer { padding: 6mm 12mm 0; gap: 5mm; } footer div { min-height: %dmm; padding: 7mm 8mm; } h2 { font-size: 8.5mm; } footer p { font-size: 6.2mm; }\n' % min(62, units - 215)
        a, b = s.index('<footer>'), s.index('</footer>'); s = s[:a] + two + s[b:]
    tmp = tv + '/_p.html'
    for kind in 'pdf', 'png':
        page = f'@page {{ size: {w}mm {h}mm; margin: 0; }}\n' if kind == 'pdf' else ''
        open(tmp, 'w', encoding='utf-8').write(s.replace('@page { size: A4; margin: 0; }', '').replace('</style>', page + css + '</style>', 1))
        out = os.path.abspath(f'{tv}/druck/Anleitung-{name}.{kind}')
        args = [edge, '--headless', '--disable-gpu', '--hide-scrollbars', '--no-pdf-header-footer', '--user-data-dir=' + os.environ['TEMP'] + r'\edge-zk']
        args += ['--print-to-pdf=' + out] if kind == 'pdf' else ['--force-device-scale-factor=3.125', f'--window-size={round(w*96/25.4)},{round(h*96/25.4)}', '--screenshot=' + out]
        args = args[1:] + ['file:///' + os.path.abspath(tmp).replace('\\', '/')]
        subprocess.run(['powershell', '-NoProfile', '-Command', "Start-Process '%s' -ArgumentList %s -Wait" % (edge, ','.join("'%s'" % x for x in args))], timeout=90)
    os.remove(tmp)
    png = f'{tv}/druck/Anleitung-{name}.png'; im = Image.open(png).convert('RGB'); os.remove(png)
    im.save(f'{tv}/druck/Anleitung-{name}.jpg', quality=95, dpi=(300, 300)); print(name, im.size)
