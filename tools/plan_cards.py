"""The "Cartas" section of docs/plano.html, used by build_plan_html.py.

Joins three sources:
- the card resources (assets/resources/cards/), for name, type, sphere, set and text
- the card scripts (cards/scripts/), to tell which cards are implemented
- cards/catalog.json, edited by hand: difficulty, feature tags and notes per card

The status is computed here, never stored in the catalog, so it cannot go stale.
"""
import html
import json
import re
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CARDS_DIR = ROOT / "assets" / "resources" / "cards" / "Revised Core Set"
SCRIPTS_DIR = ROOT / "cards" / "scripts"
CATALOG = ROOT / "cards" / "catalog.json"
SCENARIO = ROOT / "assets" / "resources" / "scenarios" / "Passage Through Mirkwood.tres"

# Same as KEYWORD_LINE in cards/card_scripts.gd
KEYWORD_LINE = re.compile(r"^((Surge|Restricted|Sentinel|Ranged|Guarded|Doomed \d+|Victory \d+)\.\s*)+$")
PLAYER_TYPES = ["Hero", "Ally", "Attachment", "Event"]
TYPE_NAMES = {"Hero": "Herói", "Ally": "Aliado", "Attachment": "Anexo", "Event": "Evento", "Enemy": "Inimigo",
              "Location": "Local", "Treachery": "Traição", "Objective": "Objetivo", "Quest": "Missão"}
DIFFICULTY = ["Trivial", "Fácil", "Média", "Difícil"]
DONE, PENDING, OTHER = "implementada", "falta", "outro cenário"


def _value(text, key):
    match = re.search(r'^%s = (.*?)(?=^\w+ = |\Z)' % key, text, re.M | re.S)
    if not match:
        return ""
    value = match.group(1).strip()
    if value.startswith('"') and value.endswith('"'):
        value = value[1:-1].replace('\\"', '"')
    return value


def script_file(name):
    """Same rule as CardScripts.file_name: "Don't Leave the Path!" -> dont_leave_the_path.gd"""
    name = unicodedata.normalize("NFKD", name.lower()).encode("ascii", "ignore").decode().replace("'", "")
    return re.sub(r"[^a-z0-9]+", "_", name).strip("_") + ".gd"


def keywords_only(card):
    if card["shadow"].strip():
        return False
    return all(KEYWORD_LINE.search(line.strip()) for line in card["text"].split("\n") if line.strip())


def load_cards():
    scenario_sets = re.findall(r'"([^"]+)"', _value(SCENARIO.read_text(encoding="utf-8"), "encounter_sets"))
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    cards = []
    for path in CARDS_DIR.glob("*.tres"):
        text = path.read_text(encoding="utf-8")
        card = {key: _value(text, key) for key in ["name", "id", "type", "sphere", "encounter_set", "quantity", "text", "shadow"]}
        if card["type"] == "Quest":
            card["text"] = (_value(text, "text_a") + "\n" + _value(text, "text_b")).strip()
        player = card["type"] in PLAYER_TYPES
        if not player and card["encounter_set"] not in scenario_sets:
            card["status"] = OTHER
        elif (SCRIPTS_DIR / script_file(card["name"])).exists() or keywords_only(card):
            card["status"] = DONE
        else:
            card["status"] = PENDING
        card["player"] = player
        card["group"] = card["sphere"] if player else card["encounter_set"]
        entry = catalog["cartas"].get(card["name"])
        if entry is None:
            raise SystemExit("cards/catalog.json has no entry for %s" % card["name"])
        card.update(entry)
        cards.append(card)
    cards.sort(key=lambda c: int(c["id"]))
    return cards, catalog["tags"]


def _plain(text):
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", text)).strip()


def _code(text):
    """`code` and *italics* from the catalog's notes"""
    parts = re.split(r"(`[^`]+`)", text)
    out = []
    for part in parts:
        if part.startswith("`") and part.endswith("`") and len(part) > 1:
            out.append("<code>%s</code>" % html.escape(part[1:-1]))
        else:
            out.append(re.sub(r"\*(.+?)\*", r"<em>\1</em>", html.escape(part, quote=False)))
    return "".join(out)


def _chip(tag, tags):
    info = tags[tag]
    cls = "tag ok" if info["pronto"] else "tag gap"
    return '<button type="button" class="%s" data-tag="%s" title="%s">%s</button>' % (
        cls, tag, html.escape(info["nome"]), tag)


def section():
    """Returns (title, html, css, js) for the section"""
    cards, tags = load_cards()
    player = [c for c in cards if c["player"]]
    scenario = [c for c in cards if not c["player"] and c["status"] != OTHER]
    other = [c for c in cards if c["status"] == OTHER]
    pending_player = [c for c in player if c["status"] == PENDING]

    def done(group):
        return sum(1 for c in group if c["status"] == DONE)

    by_difficulty = [[c for c in pending_player if c["dificuldade"] == d] for d in range(4)]
    tiles = [
        ("Cartas de jogador", "%d de %d" % (done(player), len(player)), "implementadas"),
        ("Encontro e missão de Mirkwood", "%d de %d" % (done(scenario), len(scenario)), "implementadas"),
        ("Outro cenário", str(len(other)), "cartas de encontro fora de Passage Through Mirkwood, fora do escopo do M3"),
        ("Jogador pendentes", str(len(pending_player)), " · ".join(
            "%d %s" % (len(group), DIFFICULTY[d].lower()) for d, group in enumerate(by_difficulty))),
    ]
    out = ['<p>Todas as %d cartas do Revised Core Set. O status vem dos scripts em <code>cards/scripts/</code>; '
           'dificuldade, tags e notas vêm de <code>cards/catalog.json</code>, editado à mão.</p>' % len(cards)]
    out.append('<div class="tiles">%s</div>' % "".join(
        '<div class="tile"><span class="tl">%s</span><span class="tv">%s</span><span class="ts">%s</span></div>' % (
            html.escape(a), html.escape(b), html.escape(c)) for a, b, c in tiles))

    out.append("<h3>Dificuldade</h3><ul>"
               "<li><strong>Trivial</strong>: um gancho que já existe, sem escolha</li>"
               "<li><strong>Fácil</strong>: combina ganchos e escolhas que já existem</li>"
               "<li><strong>Média</strong>: precisa de uma peça nova no engine (uma tag <span class=\"tag gap\">em rosa</span>)</li>"
               "<li><strong>Difícil</strong>: mecânica nova de regra</li></ul>")

    out.append("<h3>Por onde começar</h3><p>As cartas de jogador que faltam, das mais fáceis às mais difíceis. "
               "Tags em rosa apontam o que o engine ainda não oferece.</p><div class=\"start\">")
    for d, group in enumerate(by_difficulty):
        items = "".join('<li><strong>%s</strong> <span class="muted">%s</span> %s</li>' % (
            html.escape(c["name"]), TYPE_NAMES[c["type"]].lower(),
            "".join(_chip(t, tags) for t in c["tags"] if not tags[t]["pronto"])) for c in group)
        out.append('<div><h4>%s <span class="muted">· %d</span></h4><ul class="plain">%s</ul></div>' % (
            DIFFICULTY[d], len(group), items or '<li class="muted">nenhuma</li>'))
    out.append("</div>")

    pending = [c for c in cards if c["status"] == PENDING]
    usage = {t: sum(1 for c in pending if t in c["tags"]) for t in tags}
    order = sorted(tags, key=lambda t: (tags[t]["pronto"], -usage[t], t))
    rows = "".join('<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%d</td></tr>' % (
        _chip(t, tags), html.escape(tags[t]["nome"]), "pronto" if tags[t]["pronto"] else "<strong>falta</strong>",
        _code(tags[t]["como"]), usage[t]) for t in order)
    out.append("<h3>Tags</h3><p>O que cada carta precisa do engine. As que faltam vêm primeiro, pelo número de "
               "cartas pendentes (de Mirkwood e de jogador) que dependem delas. Clique numa tag para filtrar a tabela.</p>"
               '<div class="scroll"><table class="stack"><thead><tr><th>Tag</th><th>O que é</th><th>Engine</th>'
               "<th>Como</th><th>Pendentes</th></tr></thead><tbody>%s</tbody></table></div>" % rows)

    def options(values, labels=None):
        return "".join('<option value="%s">%s</option>' % (html.escape(v), html.escape((labels or {}).get(v, v)))
                       for v in values)

    groups = list(dict.fromkeys(c["group"] for c in cards))
    types = list(dict.fromkeys(c["type"] for c in cards))
    out.append('<h3 id="tabela-cartas">Todas as cartas</h3><div class="filters">'
               '<label>Busca<input type="search" id="f-text" placeholder="nome, nota ou tag"></label>'
               '<label>Status<select id="f-status"><option value="">todos</option>%s</select></label>'
               '<label>Tipo<select id="f-type"><option value="">todos</option>%s</select></label>'
               '<label>Esfera ou set<select id="f-group"><option value="">todos</option>%s</select></label>'
               '<label>Dificuldade<select id="f-diff"><option value="">todas</option>%s</select></label>'
               '<label>Tag<select id="f-tag"><option value="">todas</option>%s</select></label>'
               '<button type="button" id="f-clear">Limpar</button></div>'
               '<p class="muted" id="f-count"></p>' % (
                   options([DONE, PENDING, OTHER]), options(types, TYPE_NAMES), options(groups),
                   options([str(d) for d in range(4)], {str(d): DIFFICULTY[d] for d in range(4)}),
                   options(sorted(tags))))
    body = []
    for c in cards:
        status_cls = {DONE: "s-done", PENDING: "s-pending", OTHER: "s-other"}[c["status"]]
        body.append(
            '<tr data-status="%s" data-type="%s" data-group="%s" data-diff="%d" data-tags="%s" data-text="%s">'
            '<td><span title="%s">%s</span></td><td>%s</td><td>%s</td><td>%s</td>'
            '<td><span class="status %s">%s</span></td><td>%s</td><td class="chips">%s</td><td>%s</td></tr>' % (
                html.escape(c["status"]), html.escape(c["type"]), html.escape(c["group"]), c["dificuldade"],
                " ".join(c["tags"]),
                html.escape((c["name"] + " " + c.get("nota", "") + " " + " ".join(c["tags"])).lower()),
                html.escape(_plain(c["text"])), html.escape(c["name"]), TYPE_NAMES[c["type"]], html.escape(c["group"]),
                c["quantity"] or "1", status_cls, c["status"], DIFFICULTY[c["dificuldade"]],
                "".join(_chip(t, tags) for t in c["tags"]), _code(c.get("nota", ""))))
    out.append('<div class="scroll"><table class="stack" id="cards-table"><thead><tr><th>Carta</th><th>Tipo</th>'
               '<th>Esfera ou set</th><th>Qtd</th><th>Status</th><th>Dificuldade</th><th>Tags</th><th>Nota</th>'
               '</tr></thead><tbody>%s</tbody></table></div>' % "".join(body))
    return "Cartas", "\n".join(out), CSS, JS


CSS = """
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:2px;background:var(--line);margin:24px 0}
.tile{background:var(--bg);padding:18px 20px;display:flex;flex-direction:column;gap:4px}
section.band:nth-of-type(even) .tile{background:var(--bg2)}
.tl{color:var(--soft);font-size:14px}
.tv{font:300 40px/1.1 "Inter Tight",Inter,sans-serif}
.ts{color:var(--dusk);font-size:13px;line-height:1.4}
.muted{color:var(--dusk)}
.start{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:8px 32px}
.start h4{margin-top:8px}
ul.plain{list-style:none;padding:0;margin:0}
ul.plain li{padding:5px 0;border-bottom:1px solid var(--line);max-width:none}
.tag{font:12px/1 ui-monospace,Menlo,monospace;border-radius:999px;padding:4px 8px;margin:2px 4px 2px 0;cursor:pointer;border:1px solid var(--line);background:transparent;color:var(--soft);white-space:nowrap}
.tag.gap{border-color:var(--rose);color:var(--rose)}
.tag:hover,.tag:focus-visible{background:var(--line);color:var(--ink)}
td.chips{min-width:180px}
.status{font-size:13px;padding:2px 8px;border-radius:4px;white-space:nowrap}
.s-done{background:var(--line);color:var(--ink)}
.s-pending{border:1px solid var(--rose);color:var(--rose)}
.s-other{color:var(--dusk)}
.filters{display:flex;flex-wrap:wrap;gap:12px;align-items:end;margin:8px 0 12px;position:sticky;top:58px;z-index:1;background:inherit;padding:8px 0}
.filters label{display:flex;flex-direction:column;gap:4px;font-size:13px;color:var(--dusk)}
.filters input,.filters select,.filters button{font:15px Inter,system-ui,sans-serif;background:var(--bg);color:var(--ink);border:1px solid var(--line);border-radius:6px;padding:8px 10px;min-height:40px}
.filters input{width:min(260px,80vw)}
.filters button{cursor:pointer;color:var(--rose)}
#cards-table tr[hidden]{display:none}
@media(max-width:700px){.filters{position:static}}
"""

JS = """
<script>
(() => {
  const table = document.getElementById('cards-table');
  if (!table) return;
  const rows = [...table.tBodies[0].rows];
  const f = id => document.getElementById(id);
  const fields = {status: f('f-status'), type: f('f-type'), group: f('f-group'), diff: f('f-diff'), tag: f('f-tag'), text: f('f-text')};
  function apply() {
    const text = fields.text.value.trim().toLowerCase();
    let shown = 0;
    for (const row of rows) {
      const d = row.dataset;
      const ok = (!fields.status.value || d.status === fields.status.value)
        && (!fields.type.value || d.type === fields.type.value)
        && (!fields.group.value || d.group === fields.group.value)
        && (!fields.diff.value || d.diff === fields.diff.value)
        && (!fields.tag.value || d.tags.split(' ').includes(fields.tag.value))
        && (!text || d.text.includes(text));
      row.hidden = !ok;
      if (ok) shown++;
    }
    f('f-count').textContent = shown + ' de ' + rows.length + ' cartas';
  }
  for (const el of Object.values(fields)) el.addEventListener('input', apply);
  f('f-clear').addEventListener('click', () => { for (const el of Object.values(fields)) el.value = ''; apply(); });
  document.addEventListener('click', e => {
    const chip = e.target.closest('.tag[data-tag]');
    if (!chip) return;
    fields.tag.value = chip.dataset.tag;
    apply();
    if (!table.contains(chip)) document.getElementById('tabela-cartas').scrollIntoView();
  });
  apply();
})();
</script>
"""
