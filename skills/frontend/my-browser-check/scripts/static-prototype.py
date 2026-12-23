"""Converte um arquivo .dc.html (Claude Design) em HTML estático para print.

Uso: python3 -I static-prototype.py entrada.dc.html saida.html [--drop nome1,nome2]
--drop remove os blocos <sc-if value="{{nome}}"> (modais, toasts, estados vazios).
"""

import re
import sys


def main() -> None:
    source, target = sys.argv[1], sys.argv[2]
    dropped = sys.argv[4].split(",") if len(sys.argv) > 4 and sys.argv[3] == "--drop" else []

    html = open(source, encoding="utf-8").read()
    html = re.sub(r"<script.*?</script>", "", html, flags=re.S)
    html = html.replace("<helmet>", "").replace("</helmet>", "")
    for name in dropped:
        html = re.sub(r'<sc-if value="\{\{' + re.escape(name) + r'\}\}".*?</sc-if>', "", html, flags=re.S)
    html = re.sub(r"\{\{[^}]*\}\}", "", html)
    html = html.replace("<x-dc>", "<div>").replace("</x-dc>", "</div>")

    open(target, "w", encoding="utf-8").write(html)


if __name__ == "__main__":
    main()
