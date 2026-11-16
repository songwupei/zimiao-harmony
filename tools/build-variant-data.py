#!/usr/bin/env python3
"""字苗 1.4.0 数据导出：variants-region.json + traditional-library.json。

数据源：~/NutstoreFiles/Knowledge/HANZI/HANZI/05-data（可用 --data-root 覆盖）
输出：source/entry/src/main/resources/rawfile/strokes/
       variants-region.json
       traditional-library.json

这是 2026-11-16 的 draft 数据（05-data 评审中）；app 代码用 status 标记 review，
正式发布前以 05-data 收口版为准。用法：
  python3 tools/build-variant-data.py
  python3 tools/build-variant-data.py --data-root /path/to/05-data
"""

import argparse
import json
import os
import sqlite3
import sys

CHARSET_NAMES = [
    'big5-2003-full', 'big5-2003-common', 'big5-2003-less',
    'big5e-2002', 'hkscs-2016', 'gbz-40637-2021',
]
CHARSET_BIT = {name: 1 << i for i, name in enumerate(CHARSET_NAMES)}
CJK_RANGES = [(0x4E00, 0x9FFF), (0x3400, 0x4DBF), (0x20000, 0x2A6DF)]


def arr(value):
    if not value:
        return []
    try:
        out = json.loads(value)
    except Exception:
        return []
    return out if isinstance(out, list) else []


def in_70k(ch):
    code = ord(ch)
    return any(lo <= code <= hi for lo, hi in CJK_RANGES)


def mask_of(charsets):
    mask = 0
    for name in charsets:
        mask |= CHARSET_BIT.get(name, 0)
    return mask


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--data-root',
                    default=os.path.expanduser(
                        '~/NutstoreFiles/Knowledge/HANZI/HANZI/05-data'))
    ap.add_argument('--out', default=None)
    args = ap.parse_args()
    root = args.data_root
    db_path = os.path.join(root, 'db', 'hanzi.db')
    official_path = os.path.join(root, 'variants-official.json')
    tw_unmapped_path = os.path.join(root, 'db', 'tw-unmapped.tsv')
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = args.out or os.path.join(
        here, 'entry', 'src', 'main', 'resources', 'rawfile', 'strokes')
    os.makedirs(out_dir, exist_ok=True)

    # ---- variants-official 的 status ----
    official = {}
    if os.path.exists(official_path):
        doc = json.load(open(official_path, encoding='utf-8'))
        for e in doc.get('entries', []):
            standard = e.get('standard', '')
            if not standard:
                continue
            trad_status = {}
            for form in e.get('trad', []):
                if form.get('char'):
                    trad_status[form['char']] = form.get('status', 'auto')
            variant_status = {}
            for form in e.get('variants', []):
                if form.get('char'):
                    variant_status[form['char']] = form.get('status', 'auto')
            alias_status = {}
            for form in e.get('aliases', []):
                if form.get('char'):
                    alias_status[form['char']] = form.get('status', 'alias')
            official[standard] = {
                'trad': trad_status,
                'variants': variant_status,
                'aliases': alias_status,
                'trad_status': e.get('trad_status', ''),
            }

    con = sqlite3.connect(db_path)
    con.row_factory = sqlite3.Row
    conflicts = {}
    for row in con.execute('select * from conflict'):
        conflicts[row['simplified']] = row
    tw_only = []
    for row in con.execute("select * from conflict where conflict_type='tw_only'"):
        tw = arr(row['tw_standard'])
        tw_only.append({
            'char': row['simplified'],
            'twStandard': [{'char': x[0], 'level': x[1]} if isinstance(x, list) else x for x in tw],
            'note': '台湾标准字，无大陆规范字',
        })

    entries = []
    for row in con.execute('select * from simplified order by level, char'):
        standard = row['char']
        cn_trad = arr(row['cn_trad'])
        cn_variants = arr(row['cn_variants'])
        cn_aliases = arr(row['cn_aliases'])
        tw_standard = arr(row['tw_standard'])
        if not (cn_trad or cn_variants or cn_aliases or tw_standard):
            continue
        off = official.get(standard, {})
        trad_forms = [
            {'char': ch, 'status': off.get('trad', {}).get(ch, 'auto')}
            for ch in cn_trad
        ]
        variant_forms = [
            {'char': ch, 'status': off.get('variants', {}).get(ch, 'auto')}
            for ch in cn_variants
        ]
        alias_forms = [
            {'char': ch, 'status': off.get('aliases', {}).get(ch, 'unverified')}
            for ch in cn_aliases
        ]
        tw_forms = [
            {'char': x[0], 'level': x[1]} if isinstance(x, list) else
            {'char': x.get('char', ''), 'level': x.get('level', '')}
            for x in tw_standard if (isinstance(x, list) and x) or isinstance(x, dict)
        ]
        tw_forms = [x for x in tw_forms if x.get('char')]
        statuses = [f['status'] for f in trad_forms + variant_forms + alias_forms]
        if off.get('trad_status') in ('review', 'duplicate'):
            statuses.append('review')
        review = any(s in ('review', 'duplicate') for s in statuses)
        conflict = row['conflict_type'] or ''
        tw_shared = bool(conflicts.get(standard)['tw_shared']) if conflicts.get(standard) else False
        entries.append({
            'standard': standard,
            'level': row['level'] if row['level'] is not None else 0,
            'cnTrad': trad_forms,
            'cnVariants': variant_forms,
            'cnAliases': alias_forms,
            'twStandard': tw_forms,
            'twShared': tw_shared,
            'conflict': conflict,
            'status': 'review' if review else 'auto',
        })

    # ---- traditional 34,994 角色层 ----
    chars = []
    supplement = []
    skip = []
    tw_variant_count = 0
    for row in con.execute('select * from traditional order by char'):
        ch = row['char']
        if ch == '〓':
            skip.append(ch)
            continue
        if row['tw_variant_member'] == 1:
            tw_variant_count += 1
        if not in_70k(ch):
            supplement.append({
                'char': ch,
                'codepoint': row['codepoint'],
                'pinyin': row['pinyin'] or '',
                'bopomofo': row['bopomofo'] or '',
                'strokeCount': row['stroke_count'] or 0,
                'radical': row['radical'] or '',
                'reason': 'outside-70k',
            })
        chars.append([
            ch,
            arr(row['cn_roles']),
            arr(row['tw_roles']),
            row['tw_variant_member'] or 0,
            mask_of(arr(row['charsets'])),
            arr(row['simplified_cn']),
            arr(row['simplified_tw']),
            row['has_gloss'] or 0,
        ])
    tw_unmapped = 0
    if os.path.exists(tw_unmapped_path):
        with open(tw_unmapped_path, encoding='utf-8') as fh:
            tw_unmapped = max(0, sum(1 for _ in fh) - 1)

    region = {
        'version': 1,
        'generated': '2026-11-16',
        'source': 'hanzi.db 2026-11-15 + variants-official.json',
        'count': len(entries),
        'entries': entries,
        'twOnly': tw_only,
    }
    library = {
        'version': 1,
        'generated': '2026-11-16',
        'source': 'hanzi.db traditional (05-data 2026-11-15)',
        'count': len(chars) + len(skip),
        'twVariantCount': tw_variant_count,
        'twUnmappedCount': tw_unmapped,
        'twOnlyCount': len(tw_only),
        'charsets': CHARSET_NAMES,
        'skip': skip,
        'supplement': supplement,
        'chars': chars,
    }
    region_path = os.path.join(out_dir, 'variants-region.json')
    library_path = os.path.join(out_dir, 'traditional-library.json')
    with open(region_path, 'w', encoding='utf-8') as fh:
        json.dump(region, fh, ensure_ascii=False, separators=(',', ':'))
    with open(library_path, 'w', encoding='utf-8') as fh:
        json.dump(library, fh, ensure_ascii=False, separators=(',', ':'))
    stats = {
        'variantsRegion': len(entries),
        'twOnly': len(tw_only),
        'traditional': len(chars) + len(skip),
        'twVariantMember': tw_variant_count,
        'twUnmapped': tw_unmapped,
        'supplement': len(supplement),
        'skip': skip,
        'regionBytes': os.path.getsize(region_path),
        'libraryBytes': os.path.getsize(library_path),
        'regionPath': region_path,
        'libraryPath': library_path,
    }
    print(json.dumps(stats, ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
