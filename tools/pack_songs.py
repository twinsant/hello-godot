"""Build the bundled demo songs using only Python's standard library."""
import json
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "songs"
DEMOS = [
    ("elise", "献给爱丽丝", "贝多芬", "#ffa05f", "score.gd"),
    ("road", "平凡之路", "朴树", "#cf85ff", "road.gd"),
    ("sky", "天空之城", "久石让", "#78ceff", "sky.gd"),
    ("ruyuan", "如愿", "王菲", "#ff8fa5", "ruyuan.gd"),
    ("hotel", "加州旅馆", "老鹰乐队", "#9fe870", "hotel.gd"),
    ("renshijian", "人世间", "雷佳", "#ff6e63", "renshijian.gd"),
]


def encode(data):
    return (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()


def main():
    DEST.mkdir(exist_ok=True)
    catalog = []
    for song_id, title, artist, accent, source in DEMOS:
        meta = dict(version=1, id=song_id, title=title, artist=artist, accent=accent,
                    audio="audio.ogg", chart="chart.json")
        # Read the original numeric literals as data, never execute a score.
        literal = (ROOT / source).read_text(encoding="utf-8").split("const NOTES = ", 1)[1]
        rows = json.loads(literal.replace(",\n]", "\n]"))
        chart = json.dumps(rows, separators=(",", ":")).encode()
        with ZipFile(DEST / f"{song_id}.zip", "w", ZIP_STORED) as archive:
            archive.writestr(ZipInfo("manifest.json"), encode(meta))
            archive.writestr(ZipInfo(meta["audio"]), (ROOT / f"{song_id}.ogg").read_bytes())
            archive.writestr(ZipInfo(meta["chart"]), chart)
        catalog.append(dict(id=song_id, title=title, artist=artist, accent=accent,
                            size=(DEST / f"{song_id}.zip").stat().st_size))
        print(f"{song_id}.zip: {len(rows)} events")
    (DEST / "index.json").write_bytes(encode(catalog))


if __name__ == "__main__":
    main()
