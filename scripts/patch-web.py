#!/usr/bin/env python3
"""取り込んだ Web（Web/index.html）に、iOS アプリだけで使う小さな差し込み口を足す。

Web のコードは全体が1つの関数の中に閉じているので、アプリから外側で関数を差し替えることができない。
そこで取り込みのたびに、決まった目印の前へ1行だけ差し込む。中身（ふるまい）はアプリ側
（App/TiltBridge.swift が読み込み前に入れるスクリプト）にあり、ブラウザで開いたときは何も変わらない。

  ・傾き：雫を動かす関数 dripMove を、端末の傾きに合わせて向きを変える版で包む

目印が見つからない（Web 側で名前が変わった）ときは差し込まずに警告だけ出す。
その場合アプリは動くが、雫はいつもどおり真下へ流れる。
"""
import re, sys

path = sys.argv[1] if len(sys.argv) > 1 else 'Web/index.html'
src = open(path, encoding='utf-8').read()

HOOK = ("if (window.__arTilt) dripMove = window.__arTilt(dripMove, () => [W, H]);"
        "   // iOS アプリ：端末の傾きで雫の流れる向きを変える（ar-clock-ios の scripts/patch-web.py が差し込む）\n")

def warn(msg):
    print(f'::warning title=patch-web::{msg}')

if '__arTilt' in src:
    print('patch-web: tilt hook already present')
elif not re.search(r'^function dripMove\(', src, re.M) or not re.search(r'\bW = 0, H = 0\b', src):
    warn('dripMove / W, H が見つからないので、傾きの差し込み口を入れませんでした（雫は真下に流れます）')
else:
    m = re.search(r'^function dripStep\(', src, re.M)
    if not m:
        warn('dripStep が見つからないので、傾きの差し込み口を入れませんでした（雫は真下に流れます）')
    else:
        src = src[:m.start()] + HOOK + src[m.start():]
        open(path, 'w', encoding='utf-8').write(src)
        print('patch-web: tilt hook added')
