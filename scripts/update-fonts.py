#!/usr/bin/env python3
"""Fonts/ に同梱する書体を作り直す（書体を足す・版を上げるときだけ手で動かす。ビルドでは使わない）。

  python3 -m pip install fonttools brotli
  python3 scripts/update-fonts.py                     # google/fonts の main から取ってくる
  python3 scripts/update-fonts.py --gf ../google-fonts  # 手元の google/fonts から

・英字の書体（Inter / Urbanist / Archivo / Nunito）… Google Fonts が iPhone の Safari に配っている
  woff2 と @font-face をそのまま写す。中身は今まで読み込んでいたものとまったく同じ。
・LINE Seed JP … Google Fonts は約120個の小分けファイルで配っているが、全部同梱すると 3 ウェイトで約6.4MB。
  google/fonts の TTF（同じ字形）を、文字を削らずに woff2 にして 1 ウェイト 1 ファイル（合計約4.5MB）にする。
  場所ラベルは利用者が好きな文字を入れられるので、文字は絞らない。
・IBM Plex Sans JP は Web 側で日本語書体が LINE Seed JP に固定されて使われていないので入れない。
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
    args = ap.parse_args()
    from fontTools.ttLib import TTFont  # pip install fonttools brotli

    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(os.path.join(OUT, 'licenses'))
    rules = []

    # 英字：Google Fonts の @font-face をそのまま、ファイルの場所だけ手元に変える
    q = '&'.join(f"family={k.replace(' ', '+')}:wght@{v}" for k, v in LATIN.items())
    css = get(f'https://fonts.googleapis.com/css2?{q}&display=swap').decode()
    names = {}
    for subset, body in re.findall(r'/\* ([\w-]+) \*/\s*@font-face \{(.*?)\}', css, re.S):
        fam = re.search(r"font-family: '([^']+)'", body).group(1)
        url = re.search(r'url\((https://fonts\.gstatic\.com/[^)]+\.woff2)\)', body).group(1)
        if url not in names:
            name = f"{fam.replace(' ', '')}-{subset}.woff2"
            if name in names.values():
                sys.exit(f'太さで別のファイルが配られた（名前が重なる）: {name}')
            names[url] = name
            with open(os.path.join(OUT, names[url]), 'wb') as f:
                f.write(get(url))
        rules.append(f'/* {fam} {subset} */\n@font-face {{' + body.replace(url, names[url]) + '}')

    # 日本語：文字を削らずに woff2 にする（hinting も版の情報もそのまま）
    for w, stem in JP['weights'].items():
        font = TTFont(io.BytesIO(gf_file(args.gf, f"{JP['dir']}/{stem}.ttf")))
        font.flavor = 'woff2'
        font.save(os.path.join(OUT, f'{stem}.woff2'))
        rules.append(f"/* {JP['family']} {w} */\n@font-face {{\n  font-family: '{JP['family']}';\n"
                     f"  font-style: normal;\n  font-weight: {w};\n  font-display: swap;\n"
                     f"  src: url({stem}.woff2) format('woff2');\n}}")

    for fam, rel in LICENSES.items():
        with open(os.path.join(OUT, 'licenses', f"{fam.replace(' ', '')}-OFL.txt"), 'wb') as f:
            f.write(gf_file(args.gf, f'{rel}/OFL.txt'))

    head = ('/* アプリに同梱した書体（scripts/update-fonts.py が作る。手で書き換えない）。\n'
            '   どれも SIL Open Font License 1.1。ライセンス文は licenses/ にある。 */\n')
    with open(os.path.join(OUT, 'fonts.css'), 'w') as f:
        f.write(head + '\n'.join(rules) + '\n')
    total = sum(os.path.getsize(os.path.join(OUT, n)) for n in os.listdir(OUT) if n.endswith('.woff2'))
    print(f'Fonts/ : {len(rules)} faces, woff2 {total / 1e6:.2f} MB')


if __name__ == '__main__':
    main()
