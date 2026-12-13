#!/usr/bin/env python3
"""Renders PLAN.md as docs/plano.html: a roadmap with progress per milestone
computed from the checkboxes, followed by the whole plan and the card catalog
(tools/plan_cards.py, from cards/catalog.json).

Usage: python3 tools/build_plan_html.py
Run it after editing PLAN.md; the HTML is never edited by hand.
"""
import html
import re
import subprocess
from pathlib import Path

import plan_cards

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "PLAN.md"
OUTPUT = ROOT / "docs" / "plano.html"


def slug(text):
    text = re.sub(r"[^\w\s-]", "", text.lower(), flags=re.UNICODE)
    return re.sub(r"\s+", "-", text.strip())


def inline(text):
    parts = re.split(r"(`[^`]+`)", text)
    out = []
    for part in parts:
        if part.startswith("`") and part.endswith("`") and len(part) > 1:
            out.append("<code>%s</code>" % html.escape(part[1:-1]))
            continue
        s = html.escape(part, quote=False)
        s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
        s = re.sub(r"(?<!\*)\*(?!\s)(.+?)(?<!\s)\*(?!\*)", r"<em>\1</em>", s)
        s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", lambda m: '<a href="%s">%s</a>' % (link(m.group(2)), m.group(1)), s)
        out.append(s)
    return "".join(out)


def link(target):
    if target.startswith(("#", "http://", "https://")):
        return target
    return "../" + target


def render(lines):
    """Markdown subset used by PLAN.md: headings, paragraphs, nested lists,
    task lists, tables, code fences and horizontal rules."""
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if not stripped or stripped == "---":
            i += 1
            continue
        if stripped.startswith("```"):
            i += 1
            code = []
            while i < len(lines) and not lines[i].strip().startswith("```"):
                code.append(lines[i])
                i += 1
            out.append("<pre><code>%s</code></pre>" % html.escape("\n".join(code)))
            i += 1
            continue
        heading = re.match(r"^(#{3,4})\s+(.*)", line)
        if heading:
            level = len(heading.group(1))
            title = heading.group(2)
            out.append('<h%d id="%s">%s</h%d>' % (level, slug(title), inline(title), level))
            i += 1
            continue
        if stripped.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                cells = [c.strip() for c in lines[i].strip().strip("|").split("|")]
                if not all(re.fullmatch(r":?-+:?", c) for c in cells):
                    rows.append(cells)
                i += 1
            head = "".join("<th>%s</th>" % inline(c) for c in rows[0])
            body = "".join("<tr>%s</tr>" % "".join("<td>%s</td>" % inline(c) for c in r) for r in rows[1:])
            out.append('<div class="scroll"><table class="stack"><thead><tr>%s</tr></thead><tbody>%s</tbody></table></div>' % (head, body))
            continue
        if re.match(r"^(\s*)([-*]|\d+\.)\s", line):
            block = []
            while i < len(lines) and re.match(r"^(\s*)([-*]|\d+\.)\s|^\s{2,}\S", lines[i]):
                block.append(lines[i])
                i += 1
            out.append(render_list(block))
            continue
        para = [stripped]
        i += 1
        while i < len(lines) and lines[i].strip() and not re.match(r"^(#|\||```|\s*[-*]\s|\s*\d+\.\s)", lines[i]):
            para.append(lines[i].strip())
            i += 1
        out.append("<p>%s</p>" % inline(" ".join(para)))
    return "\n".join(out)


def render_list(block):
    items = []
    for line in block:
        m = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)", line)
        if m:
            items.append([len(m.group(1)), m.group(2), m.group(3)])
        elif items:
            items[-1][2] += " " + line.strip()
    return _list(items, 0)[0]


def _list(items, start):
    indent = items[start][0]
    ordered = items[start][1][0].isdigit()
    tasks = any(re.match(r"\[[ xX]\]\s", it[2]) for it in items if it[0] == indent)
    tag = "ol" if ordered else "ul"
    out = ['<%s%s>' % (tag, ' class="tasks"' if tasks else "")]
    i = start
    while i < len(items) and items[i][0] >= indent:
        if items[i][0] > indent:
            sub, i = _list(items, i)
            out[-1] = out[-1].replace("</li>", sub + "</li>")
            continue
        text = items[i][2]
        task = re.match(r"\[([ xX])\]\s+(.*)", text)
        if task:
            done = task.group(1).lower() == "x"
            out.append('<li class="%s"><span class="box" aria-label="%s"></span><span>%s</span></li>' % (
                "done" if done else "open", "feito" if done else "pendente", inline(task.group(2))))
        else:
            out.append("<li>%s</li>" % inline(text))
        i += 1
    out.append("</%s>" % tag)
    return "".join(out), i


def split_sections(text):
    sections = []
    current = None
    for line in text.splitlines():
        m = re.match(r"^##\s+(.*)", line)
        if m:
            current = {"title": m.group(1).strip(), "lines": []}
            sections.append(current)
        elif current is not None:
            current["lines"].append(line)
    return sections


def milestone_overview(text):
    rows = {}
    for m in re.finditer(r"^\|\s*\*\*(M\d)\*\*\s*(✅)?\s*\|\s*([^|]+)\|\s*([^|]+)\|", text, re.M):
        rows[m.group(1)] = {"done": bool(m.group(2)), "name": m.group(3).strip(), "criterion": m.group(4).strip()}
    return rows


def progress(lines):
    body = "\n".join(lines)
    return len(re.findall(r"- \[[xX]\]", body)), len(re.findall(r"- \[[ xX]\]", body))


def bar(done, total):
    pct = 0 if total == 0 else round(100 * done / total)
    return '<div class="bar" role="img" aria-label="%d de %d tarefas"><span style="width:%d%%"></span></div>' % (done, total, pct)


def updated_at():
    try:
        out = subprocess.run(["git", "log", "-1", "--format=%cd", "--date=format:%d/%m/%Y", "--", "PLAN.md"],
                             cwd=ROOT, capture_output=True, text=True).stdout.strip()
        return out
    except OSError:
        return ""


def build():
    text = SOURCE.read_text(encoding="utf-8")
    sections = split_sections(text)
    overview = milestone_overview(text)
    milestones = [s for s in sections if re.match(r"M\d\b", s["title"])]
    others = {s["title"]: s for s in sections if s not in milestones}

    current = next((key for key, row in overview.items() if not row["done"]), None)
    track = []
    for s in milestones:
        key = s["title"].split()[0]
        row = overview.get(key, {"done": False, "name": s["title"], "criterion": ""})
        done, total = progress(s["lines"])
        status = "concluído" if row["done"] else ("próximo" if key == current else "adiante")
        cls = "done" if row["done"] else ("now" if key == current else "later")
        track.append(
            '<a class="stop %s" href="#%s"><span class="key">%s</span><span class="name">%s</span>'
            '<span class="status">%s · %d de %d tarefas</span>%s<span class="crit">%s</span></a>' % (
                cls, slug(s["title"]), key, html.escape(row["name"]), status, done, total, bar(done, total), inline(row["criterion"])))

    lede = ""
    if current:
        row = overview[current]
        finished = [k for k, r in overview.items() if r["done"]]
        lede = "%s Próximo: <strong>%s — %s</strong>. %s" % (
            ("%s concluído%s." % (", ".join(finished), "s" if len(finished) > 1 else "")) if finished else "",
            current, html.escape(row["name"]), inline(row["criterion"]))

    nav = []
    body = []
    order = [t for t in others if t.startswith("Estado atual")] + [t for t in others if t.startswith("Princípios")]
    for title in order:
        nav.append('<a href="#%s">%s</a>' % (slug(title), html.escape(title.split(" (")[0])))
        body.append('<section class="band" id="%s"><div class="wrap"><h2>%s</h2>%s</div></section>' % (
            slug(title), inline(title), render(others[title]["lines"])))
    for s in milestones:
        key = s["title"].split()[0]
        done, total = progress(s["lines"])
        nav.append('<a href="#%s">%s</a>' % (slug(s["title"]), key))
        name = s["title"].split("—", 1)[-1].strip()
        body.append(
            '<section class="band milestone %s" id="%s"><div class="wrap">'
            '<div class="mhead"><span class="mkey">%s</span><div><h2>%s</h2>'
            '<p class="count">%d de %d tarefas</p>%s</div></div>%s</div></section>' % (
                "is-done" if overview.get(key, {}).get("done") else "",
                slug(s["title"]), key, inline(name), done, total, bar(done, total), render(s["lines"])))
    cards_title, cards_html, cards_css, cards_js = plan_cards.section()
    nav.append('<a href="#%s">%s</a>' % (slug(cards_title), cards_title))
    body.append('<section class="band" id="%s"><div class="wrap"><h2>%s</h2>%s</div></section>' % (
        slug(cards_title), cards_title, cards_html))
    for title in [t for t in others if t not in order and t != "Visão geral"]:
        nav.append('<a href="#%s">%s</a>' % (slug(title), html.escape(title)))
        body.append('<section class="band" id="%s"><div class="wrap"><h2>%s</h2>%s</div></section>' % (
            slug(title), inline(title), render(others[title]["lines"])))

    page = TEMPLATE.format(
        updated=updated_at(), lede=lede, track="".join(track), nav="".join(nav), body="\n".join(body),
        cards_css=cards_css, cards_js=cards_js)
    OUTPUT.parent.mkdir(exist_ok=True)
    OUTPUT.write_text(page, encoding="utf-8")
    print("Wrote %s" % OUTPUT.relative_to(ROOT))


TEMPLATE = """<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Plano do LOTRCardGame</title>
<meta name="claude:search" content="Plano de desenvolvimento do LOTRCardGame, um jogo de cartas digital em Godot. Mostra um roteiro com cinco milestones e o progresso de cada um, seguido de objetivos, critérios de pronto e listas de tarefas com checkbox. Fundo escuro ameixa com destaques rosa, no estilo de um roadmap.">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Inter+Tight:wght@300;600&family=Inter:wght@400;600&display=swap" rel="stylesheet">
<style>
:root{{color-scheme:dark;--bg:#1a0f1f;--bg2:#241629;--ink:#fff;--soft:#d9cfe0;--dusk:#8f7aa8;--rose:#ff8fa3;--line:#3a2a42}}
*{{box-sizing:border-box;min-width:0}}
body{{margin:0;background:var(--bg);color:var(--ink);font:16px/1.6 Inter,system-ui,sans-serif;overflow-x:clip}}
a{{color:var(--rose)}}
.band{{padding-block:clamp(28px,4vw,56px);padding-left:max(5vw,16px);padding-right:max(5vw,16px)}}
.wrap{{max-width:1240px;margin:0 auto}}
header.band{{padding-bottom:24px}}
h1,h2{{font-family:"Inter Tight",Inter,sans-serif;font-weight:300;line-height:1.05;margin:0}}
h1{{font-size:clamp(36px,6vw,52px)}}
h2{{font-size:clamp(28px,4vw,40px);margin-bottom:20px}}
h3{{font:600 19px/1.3 "Inter Tight",Inter,sans-serif;margin:32px 0 10px}}
h4{{font-size:16px;margin:24px 0 8px}}
.lede{{font-size:clamp(17px,2vw,20px);color:var(--soft);max-width:62ch;margin:16px 0 0}}
.lede strong{{color:var(--ink)}}
.updated{{color:var(--dusk);font-size:14px;margin-top:8px}}
.track{{display:grid;grid-template-columns:minmax(0,1fr);gap:2px;margin-top:36px;background:var(--line)}}
.stop{{display:grid;grid-template-columns:88px minmax(0,1fr);column-gap:16px;row-gap:4px;padding:18px 16px;background:var(--bg);color:var(--ink);text-decoration:none}}
.stop .key{{grid-row:span 4}}
@media(min-width:1000px){{.track{{grid-template-columns:repeat(5,minmax(0,1fr))}}.stop{{display:flex;flex-direction:column;gap:6px;padding:22px 20px 24px;min-height:250px}}}}
.stop:hover,.stop:focus-visible{{background:var(--bg2)}}
.stop .key{{font:300 56px/1 "Inter Tight",Inter,sans-serif;color:var(--dusk)}}
.stop.now .key{{color:var(--rose)}}
.stop.done .key{{color:var(--ink)}}
.stop .name{{font-weight:600;font-size:18px}}
.stop .status{{font-size:14px;color:var(--soft)}}
.stop .crit{{font-size:14px;color:var(--soft);line-height:1.45}}
.bar{{height:6px;background:var(--line);border-radius:3px;overflow:hidden;margin:4px 0}}
.bar span{{display:block;height:100%;background:var(--dusk)}}
.now .bar span,.milestone .bar span{{background:var(--rose)}}
.is-done .bar span{{background:var(--ink)}}
nav.scroll{{display:flex;gap:4px;overflow-x:auto;position:sticky;top:0;z-index:2;background:var(--bg);border-block:1px solid var(--line);padding:8px max(5vw,16px)}}
nav.scroll a{{flex:none;color:var(--soft);text-decoration:none;padding:10px 12px;border-radius:6px;font-size:15px}}
nav.scroll a:hover,nav.scroll a:focus-visible{{background:var(--bg2);color:var(--ink)}}
section.band:nth-of-type(even){{background:var(--bg2)}}
.mhead{{display:grid;grid-template-columns:auto minmax(0,1fr);gap:24px;align-items:center;margin-bottom:24px}}
.mhead h2{{margin:0}}
.mkey{{font:300 clamp(64px,10vw,110px)/0.9 "Inter Tight",Inter,sans-serif;color:var(--rose)}}
.is-done .mkey{{color:var(--ink)}}
.count{{margin:8px 0 4px;color:var(--soft);font-size:15px}}
p,li{{max-width:75ch}}
ul,ol{{padding-left:22px}}
li{{margin:4px 0}}
ul.tasks{{list-style:none;padding:0}}
ul.tasks li{{display:grid;grid-template-columns:22px minmax(0,1fr);gap:10px;padding:6px 0;border-bottom:1px solid var(--line)}}
.box{{width:16px;height:16px;border:2px solid var(--dusk);border-radius:50%;margin-top:4px}}
li.done .box{{background:var(--rose);border-color:var(--rose)}}
li.done>span:last-child{{color:var(--soft)}}
code{{font:14px ui-monospace,Menlo,monospace;background:var(--line);padding:1px 5px;border-radius:4px;overflow-wrap:anywhere}}
pre{{background:#120a16;padding:16px;border-radius:8px;overflow-x:auto;line-height:1.45}}
pre code{{background:none;padding:0}}
.scroll{{overflow-x:auto}}
table{{border-collapse:collapse;width:100%;font-size:15px}}
th,td{{text-align:left;padding:10px 12px;border-bottom:1px solid var(--line);vertical-align:top}}
th{{color:var(--dusk);font-weight:600}}
footer{{color:var(--dusk);font-size:14px}}
@media(max-width:600px){{table{{font-size:13px}}.stack thead{{display:none}}.stack tr{{display:grid;padding-block:10px}}.stack td{{display:flow-root;border:0;padding:3px 0;padding-inline-start:8em;text-align:start}}.stack td::before{{content:attr(data-l);float:inline-start;width:7.5em;margin-inline-start:-8em;white-space:normal;color:var(--dusk)}}.stack td:empty{{display:none}}.mhead{{grid-template-columns:1fr}}}}
@media(prefers-reduced-motion:no-preference){{html{{scroll-behavior:smooth}}}}
html{{scroll-padding-top:72px}}
{cards_css}</style>
<script>new MutationObserver(()=>{{for(const c of document.querySelectorAll('.stack td:not([data-l])')){{let i=0,p=c;while(p=p.previousElementSibling)i+=p.colSpan;c.dataset.l=c.closest('table').rows[0].cells[i]?.textContent||''}}}}).observe(document,{{childList:true,subtree:true}})</script>
</head>
<body>
<header class="band"><div class="wrap">
<h1>Plano do LOTRCardGame</h1>
<p class="lede">{lede}</p>
<p class="updated">Gerado de PLAN.md · atualizado em {updated} · ver também a <a href="arquitetura.html">arquitetura</a></p>
<div class="track">{track}</div>
</div></header>
<nav class="scroll" aria-label="Seções">{nav}</nav>
{body}
<footer class="band"><div class="wrap">Esta página é gerada por <code>tools/build_plan_html.py</code>; edite PLAN.md e rode o script de novo.</div></footer>
{cards_js}</body>
</html>
"""

if __name__ == "__main__":
    build()
