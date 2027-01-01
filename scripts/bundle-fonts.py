#!/usr/bin/env python3
"""取り込んだ Web（Web/）が書体をネットから読まないようにする。scripts/sync-web.sh が最後に呼ぶ。

  ・Fonts/ の書体・fonts.css・ライセンス文を Web/fonts/ に写す
  ・index.html の Google Fonts の <link> を、同梱の fonts/fonts.css に差し替える

ブラウザで開く Web 版（ar-clock）は今までどおり Google Fonts を使う。差し替えるのはアプリに入れる Web/ だけ。

Web 側で書体が増えた・太さが変わった・読み込み方が変わったときは、黙って崩れたりネットに戻ったりしないよう
ビルドを止める（Fonts/ を scripts/update-fonts.py で作り直してから取り込み直す）。
"""
import os, re, shutil, sys
from urllib.parse import parse_qs, urlparse

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
SRC = os.path.join(ROOT, 'Fonts')
web = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'Web')
html_path = os.path.join(web, 'index.html')

# Google Fonts で頼んでいても同梱しない書体（Web 側で使われていないもの）と、そう言える目印
UNUSED = {'IBM Plex Sans JP': "let jaFont = 'line';"}


def fail(msg):
    print(f'::error title=bundle-fonts::{msg}')
    sys.exit(1)


html = open(html_path, encoding='utf-8').read()
links = list(re.finditer(r'<link\b[^>]*https://fonts\.googleapis\.com/css2\?[^>]*>\n?', html))
if len(links) != 1:
    fail(f'Google Fonts の <link> が {len(links)} 個ある（1 個のはず）。読み込み方が変わったので scripts/bundle-fonts.py を見直す')
link = links[0]
url = re.search(r'href="([^"]+)"', link.group(0)).group(1).replace('&amp;', '&')

# 頼んでいる書体と太さが、同梱したものに入っているか
css = open(os.path.join(SRC, 'fonts.css'), encoding='utf-8').read()
have = {}
for body in re.findall(r'@font-face \{(.*?)\}', css, re.S):
    fam = re.search(r"font-family: '([^']+)'", body).group(1)
    have.setdefault(fam, set()).add(re.search(r'font-weight: (\d+)', body).group(1))
for spec in parse_qs(urlparse(url).query).get('family', []):
    fam, _, axes = spec.partition(':')
    weights = set(axes.split('@', 1)[1].split(';')) if '@' in axes else {'400'}
    if fam in UNUSED:
        if UNUSED[fam] not in html:
            fail(f'{fam} を使うようになったかもしれない（目印 {UNUSED[fam]!r} がない）。Fonts/ に入れるか確かめる')
        continue
    if not weights <= have.get(fam, set()):
        fail(f'{fam} {sorted(weights - have.get(fam, set()))} が Fonts/ にない。scripts/update-fonts.py で作り直す')

# 日本語書体は、アプリで出す字だけに絞ってある。Web に新しい字が増えていたら知らせる
# （その字だけ端末の書体で出るので、取り込みは止めない。コメントの中の字は画面に出ないので数えない）
chars_path = os.path.join(SRC, 'LINESeedJP-chars.txt')
if os.path.isfile(chars_path):
    have_ch = set(open(chars_path, encoding='utf-8').read())
    shown = re.sub(r'<!--.*?-->|/\*.*?\*/', '', html, flags=re.S)
    shown = re.sub(r'(^|\s)//.*$', '', shown, flags=re.M)
    need = {ch for ch in shown if ord(ch) > 0x7E and not 0xD800 <= ord(ch) <= 0xDFFF}
    miss = sorted(need - have_ch)
    if miss:
        print(f'::warning title=bundle-fonts::日本語書体にない字が Web に増えた（{"".join(miss[:20])}／{len(miss)}字）。'
              'その字は端末の書体で出る。そろえるには python3 scripts/update-fonts.py で書体を作り直す')

html = html[:link.start()] + '<link rel="stylesheet" href="fonts/fonts.css">\n' + html[link.end():]
if re.search(r'fonts\.(googleapis|gstatic)\.com', html):
    fail('index.html に Google Fonts への読み込みがまだ残っている')
open(html_path, 'w', encoding='utf-8').write(html)

dst = os.path.join(web, 'fonts')
shutil.rmtree(dst, ignore_errors=True)
shutil.copytree(SRC, dst)
for name in re.findall(r'url\(([^)]+)\)', css):
    if not os.path.isfile(os.path.join(dst, name)):
        fail(f'fonts.css が指す {name} がない')
print(f'bundle-fonts: {len(have)} families from Fonts/ -> Web/fonts/, Google Fonts link replaced')
