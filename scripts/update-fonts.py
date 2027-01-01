#!/usr/bin/env python3
"""Fonts/ に同梱する書体を作り直す（書体を足す・版を上げるときだけ手で動かす。ビルドでは使わない）。

  python3 -m pip install fonttools brotli
  python3 scripts/update-fonts.py                     # google/fonts の main から取ってくる
  python3 scripts/update-fonts.py --gf ../google-fonts  # 手元の google/fonts から

・英字の書体（Inter / Urbanist / Archivo / Nunito）… Google Fonts が iPhone の Safari に配っている
  woff2 と @font-face をそのまま写す。ただし使わない文字の組（キリル・ギリシャ・ベトナム）は入れない。
  ラテン拡張（アクセント付きの字）は、場所ラベルに使う Urbanist だけ残す。
・LINE Seed JP … 全部の字を入れると 3 ウェイトで約4.5MB になるので、アプリで出す字だけに絞る：
  英数字・記号・ひらがな・カタカナ・全角記号と、Web/index.html に書かれている漢字などの字（CHARS に書き出す）。
  Web 側で新しい字が増えたら、scripts/bundle-fonts.py が取り込みのときに知らせる → これを（--reuse なしで）動かし直す。
  場所ラベルに利用者が入れた、ここにない字は、端末の書体で表示される。
・IBM Plex Sans JP は Web 側で日本語書体が LINE Seed JP に固定されて使われていないので入れない。

  python3 scripts/update-fonts.py --reuse   # ネットから取らず、今の Fonts/ を元に作り直す（字を減らすだけのとき。今ない字は足せない）
"""
import argparse, io, os, re, shutil, sys, urllib.request

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
OUT = os.path.join(ROOT, 'Fonts')
UA = ('Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1')
GF_RAW = 'https://raw.githubusercontent.com/google/fonts/main/'

# Web 側（ar-clock の index.html）の Google Fonts 読み込みと同じ太さ
LATIN = {'Inter': '400;500;600;700', 'Urbanist': '600;800;900', 'Archivo': '600;800;900', 'Nunito': '900'}
JP = {'family': 'LINE Seed JP', 'dir': 'ofl/lineseedjp',
      'weights': {400: 'LINESeedJP-Regular', 700: 'LINESeedJP-Bold', 800: 'LINESeedJP-ExtraBold'}}
# 使う文字の組（Google Fonts の名前）。これ以外は入れない
KEEP = {'Inter': {'latin'}, 'Urbanist': {'latin', 'latin-ext'}, 'Archivo': {'latin'}, 'Nunito': {'latin'}}
CHARS = os.path.join(OUT, 'LINESeedJP-chars.txt')   # 日本語書体に入れた字の一覧（bundle-fonts.py が照らし合わせる）
# いつも入れておく字：英数字・Latin-1・句読点や記号・ひらがな・カタカナ・全角の英数記号
BASE = ''.join(chr(c) for r in [(0x20, 0x7E), (0xA0, 0xFF), (0x2010, 0x2027), (0x2030, 0x203B), (0x2190, 0x2199),
                                  (0x2460, 0x2473), (0x25A0, 0x25CF), (0x2600, 0x2613), (0x3000, 0x303F), (0x3040, 0x309F),
                                  (0x30A0, 0x30FF), (0xFF01, 0xFF5E), (0xFF61, 0xFF9F)] for c in range(r[0], r[1] + 1))


def web_chars(web):
    """Web/index.html に出てくる、ASCII 以外の字"""
    html = open(os.path.join(web, 'index.html'), encoding='utf-8').read()
    return {ch for ch in html if ord(ch) > 0x7E and not 0xD800 <= ord(ch) <= 0xDFFF}


LICENSES = {'Inter': 'ofl/inter', 'Urbanist': 'ofl/urbanist', 'Archivo': 'ofl/archivo',
            'Nunito': 'ofl/nunito', 'LINE Seed JP': 'ofl/lineseedjp'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def gf_file(gf, rel):
    if gf:
        with open(os.path.join(gf, rel), 'rb') as f:
            return f.read()
    return get(GF_RAW + rel)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--gf', help='手元の google/fonts のフォルダ（なければ GitHub から取る）')
    ap.add_argument('--web', default=os.path.join(ROOT, 'Web'), help='取り込んだ Web（字を拾う。既定は Web/）')
    ap.add_argument('--reuse', action='store_true', help='ネットから取らず、今の Fonts/ を元に作り直す')
    args = ap.parse_args()
    from fontTools.ttLib import TTFont  # pip install fonttools brotli
    from fontTools import subset

    chars = sorted(set(BASE) | web_chars(args.web))
    if args.reuse:   # 今の Fonts/ をいったん退避して、そこから作る
        old = OUT + '.old'
        shutil.rmtree(old, ignore_errors=True)
        shutil.move(OUT, old)
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(os.path.join(OUT, 'licenses'))
    rules = []

    # 英字：Google Fonts の @font-face をそのまま、ファイルの場所だけ手元に変える
    if args.reuse:
        css = open(os.path.join(old, 'fonts.css'), encoding='utf-8').read()
        for part, body in re.findall(r'/\* ([\w -]+) \*/\s*@font-face \{(.*?)\}', css, re.S):
            fam, _, sub = part.rpartition(' ')
            if fam in KEEP and sub in KEEP[fam]:
                name = re.search(r'url\(([^)]+\.woff2)\)', body).group(1)
                shutil.copy(os.path.join(old, name), os.path.join(OUT, name))
                rules.append(f'/* {fam} {sub} */\n@font-face {{' + body + '}')
    else:
        q = '&'.join(f"family={k.replace(' ', '+')}:wght@{v}" for k, v in LATIN.items())
        css = get(f'https://fonts.googleapis.com/css2?{q}&display=swap').decode()
        names = {}
        for sub, body in re.findall(r'/\* ([\w-]+) \*/\s*@font-face \{(.*?)\}', css, re.S):
            fam = re.search(r"font-family: '([^']+)'", body).group(1)
            if sub not in KEEP.get(fam, set()):
                continue
            url = re.search(r'url\((https://fonts\.gstatic\.com/[^)]+\.woff2)\)', body).group(1)
            if url not in names:
                name = f"{fam.replace(' ', '')}-{sub}.woff2"
                if name in names.values():
                    sys.exit(f'太さで別のファイルが配られた（名前が重なる）: {name}')
                names[url] = name
                with open(os.path.join(OUT, names[url]), 'wb') as f:
                    f.write(get(url))
            rules.append(f'/* {fam} {sub} */\n@font-face {{' + body.replace(url, names[url]) + '}')

    # 日本語：アプリで出す字だけに絞って woff2 にする（字形・字詰めはそのまま）
    opts = subset.Options()
    opts.flavor = 'woff2'
    opts.layout_features = ['*']      # 字詰め（palt・kern など）を残す
    opts.name_IDs = ['*']
    opts.notdef_outline = True
    for w, stem in JP['weights'].items():
        data = open(os.path.join(old, f'{stem}.woff2'), 'rb').read() if args.reuse else gf_file(args.gf, f"{JP['dir']}/{stem}.ttf")
        font = TTFont(io.BytesIO(data))
        sub = subset.Subsetter(opts)
        sub.populate(text=''.join(chars))
        sub.subset(font)
        font.flavor = 'woff2'
        font.save(os.path.join(OUT, f'{stem}.woff2'))
        rules.append(f"/* {JP['family']} {w} */\n@font-face {{\n  font-family: '{JP['family']}';\n"
                     f"  font-style: normal;\n  font-weight: {w};\n  font-display: swap;\n"
                     f"  src: url({stem}.woff2) format('woff2');\n}}")

    with open(CHARS, 'w', encoding='utf-8') as f:
        f.write(''.join(chars) + '\n')
    for fam, rel in LICENSES.items():
        lic = f"{fam.replace(' ', '')}-OFL.txt"
        if args.reuse:
            shutil.copy(os.path.join(old, 'licenses', lic), os.path.join(OUT, 'licenses', lic))
        else:
            with open(os.path.join(OUT, 'licenses', lic), 'wb') as f:
                f.write(gf_file(args.gf, f'{rel}/OFL.txt'))
    if args.reuse:
        shutil.rmtree(old)

    head = ('/* アプリに同梱した書体（scripts/update-fonts.py が作る。手で書き換えない）。\n'
            '   どれも SIL Open Font License 1.1。ライセンス文は licenses/ にある。 */\n')
    with open(os.path.join(OUT, 'fonts.css'), 'w') as f:
        f.write(head + '\n'.join(rules) + '\n')
    total = sum(os.path.getsize(os.path.join(OUT, n)) for n in os.listdir(OUT) if n.endswith('.woff2'))
    print(f'Fonts/ : {len(rules)} faces, woff2 {total / 1e6:.2f} MB')


if __name__ == '__main__':
    main()
