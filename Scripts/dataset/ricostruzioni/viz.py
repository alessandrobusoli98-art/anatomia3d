import json, sys, numpy as np, matplotlib
matplotlib.use("Agg"); import matplotlib.pyplot as plt
from ligkit import Bone
def viz(items, bones, center, out, half=70):
    fig, ax = plt.subplots(1, 3, figsize=(21, 7))
    views = [((0, 1), "frontale x/y"), ((2, 1), "sagittale z/y"), ((0, 2), "dall'alto x/z")]
    cmap = plt.get_cmap("tab20")
    for a, ((i, j), t) in zip(ax, views):
        k = 3 - i - j
        for B in bones:
            s = B.S[np.abs(B.S[:, k] - center[k]) < 3]; a.scatter(s[:, i], s[:, j], s=1, c="lightgray")
        for n, x in enumerate(items):
            P = np.array(x["positions"]).reshape(-1, 3); a.scatter(P[:, i], P[:, j], s=1, color=cmap(n % 20), label=x["nameEN"][:38])
        a.set_xlim(center[i] - half, center[i] + half); a.set_ylim(center[j] - half, center[j] + half); a.set_aspect("equal"); a.set_title(t)
    ax[0].legend(fontsize=7, markerscale=6, loc="upper left")
    plt.savefig(out, dpi=60); plt.close()
