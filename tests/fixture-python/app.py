"""命令行待办清单。"""

import argparse
import json
import sys
from pathlib import Path


def load(db: Path) -> list[dict]:
    if not db.exists():
        return []
    return json.loads(db.read_text())


def save(db: Path, items: list[dict]) -> None:
    db.write_text(json.dumps(items, ensure_ascii=False))


def add(items: list[dict], text: str) -> list[dict]:
    text = text.strip()
    if not text:
        raise ValueError("待办内容不能为空")
    return items + [{"text": text, "done": False}]


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="todo")
    p.add_argument("--db", type=Path, default=Path("todo.json"))
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("add")
    a.add_argument("text")
    sub.add_parser("list")
    args = p.parse_args(argv)

    items = load(args.db)
    if args.cmd == "add":
        try:
            items = add(items, args.text)
        except ValueError as e:
            print(f"错误：{e}", file=sys.stderr)
            return 1
        save(args.db, items)
        print(f"已添加：{args.text.strip()}")
    elif args.cmd == "list":
        for i, it in enumerate(items, 1):
            print(f"{i}. [{'x' if it['done'] else ' '}] {it['text']}")
    return 0
