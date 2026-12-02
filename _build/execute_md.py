"""Execute the ```python blocks in a markdown file and write a copy with outputs and figures.

Usage: python execute_md.py input.src.md output.md
Blocks fenced as ```python skip are shown but not run. Figures go to <output dir>/figures/.
"""
import io, os, re, sys, traceback, contextlib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import warnings
plt.show = lambda *a, **k: None   # figures are saved below instead
warnings.filterwarnings("ignore", category=DeprecationWarning)

src, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
out_dir = os.path.dirname(os.path.abspath(out))
fig_dir = os.path.join(out_dir, "figures")
os.makedirs(fig_dir, exist_ok=True)
os.chdir(out_dir)

text = open(src, encoding="utf-8").read()
parts = re.split(r"(```python(?: skip)?\n.*?\n```)", text, flags=re.S)
ns = {"__name__": "__main__"}
result, fig_n, n_err = [], 0, 0
for part in parts:
    m = re.match(r"```python( skip)?\n(.*?)\n```", part, flags=re.S)
    if not m:
        result.append(part)
        continue
    skip, code = m.group(1), m.group(2)
    result.append("```python\n" + code + "\n```")
    if skip:
        continue
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(buf):
        try:
            exec(compile(code, "<block>", "exec"), ns)
        except Exception:
            n_err += 1
            traceback.print_exc(limit=3)
    output = buf.getvalue().rstrip()
    if output:
        print(output)
        lines = "\n".join("#> " + l for l in output.splitlines())
        result.append("\n\n```\n" + lines + "\n```")
    for num in plt.get_fignums():
        fig_n += 1
        name = f"figures/py-fig-{fig_n}.png"
        plt.figure(num).savefig(name, dpi=110, bbox_inches="tight")
        result.append(f"\n\n![]({name})")
    plt.close("all")

header = "<!-- Generated from mapbox_tutorial_python.src.md by _build/execute_md.py. Edit the .src.md file. -->\n\n"
open(out, "w", encoding="utf-8").write(header + "".join(result))
print(f"\nDone: {fig_n} figures, {n_err} blocks with errors")
