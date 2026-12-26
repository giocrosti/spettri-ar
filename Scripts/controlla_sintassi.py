"""Errori di sintassi nei file Swift senza un Mac: python Scripts/controlla_sintassi.py

Serve `pip install tree-sitter tree-sitter-swift`. Non controlla i tipi: quello lo fa solo la compilazione.
Due avvisi sono noti e falsi, il codice compila: sono in NOTI."""
import sys
from pathlib import Path

import tree_sitter_swift
from tree_sitter import Language, Parser

ROOT = Path(__file__).resolve().parents[1]
NOTI = {('Ballistics.swift', b'min'), ('GhostCloth.swift', b'let sheets')}


def errors(node, found):
    if node.type == 'ERROR' or node.is_missing:
        found.append((node.start_point[0] + 1, node.text[:70]))
        return
    for child in node.children:
        errors(child, found)


parser = Parser(Language(tree_sitter_swift.language()))
wrong = 0
for path in sorted(p for folder in ('App', 'Core', 'UITests') for p in (ROOT / folder).rglob('*.swift')):
    found = []
    errors(parser.parse(path.read_bytes()).root_node, found)
    for line, text in found:
        if (path.name, text) not in NOTI:
            wrong += 1
            print(f'{path.relative_to(ROOT)}:{line}: {text!r}')
print('Nessun errore di sintassi.' if not wrong else f'{wrong} errori.')
sys.exit(bool(wrong))
