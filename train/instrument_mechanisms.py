"""Record internal mechanism quantities of the screened SNN arms.

The training source is executed with small wrappers inserted before its main
block. The canonical script and the saved checkpoints are left unchanged.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import train_snn_dvs as T

DATA = os.path.join(HERE, "data")
CKPT = os.path.join(HERE, "probe_ckpts")
SOURCE = os.path.join(HERE, "train_snn_dvs.py")

INSERT = '''
PROBE = {"alif_a": [], "ltc_beta": None, "ltc_spikes": [], "rec_w": None}

_orig_alif = lif_step_alif
def _logged_alif(v, i, a):
    v2, s2, a2 = _orig_alif(v, i, a)
    PROBE["alif_a"].append(a2.detach().cpu().numpy().copy())
    return v2, s2, a2
lif_step_alif = _logged_alif

_orig_beta = lif_step_beta
def _logged_beta(v, i, beta):
    if PROBE["ltc_beta"] is None:
        arr = beta.detach().cpu().numpy() if torch.is_tensor(beta) else np.asarray(beta)
        PROBE["ltc_beta"] = np.ravel(arr).copy()
    v2, s2 = _orig_beta(v, i, beta)
    PROBE["ltc_spikes"].append(s2.detach().sum(dim=0).cpu().numpy().copy())
    return v2, s2
lif_step_beta = _logged_beta

_orig_rec = recurrent_input
def _logged_rec(net, s_prev):
    if PROBE["rec_w"] is None:
        _, f = net.fc1.int_weights()
        qmin, qmax = qrange(net.rec.bits)
        wq = torch.clamp(torch.round(net.rec.weight.detach() * (2 ** f)), qmin, qmax)
        arr = wq.cpu().numpy().astype(np.float64)
        PROBE["rec_w"] = {
            "shape": list(arr.shape),
            "mean_abs": float(np.mean(np.abs(arr))),
            "max_abs": float(np.max(np.abs(arr))),
            "frac_nonzero": float(np.mean(arr != 0)),
            "frac_at_cap": float(np.mean(np.abs(arr) >= qmax)),
            "cap": qmax,
        }
    return _orig_rec(net, s_prev)
recurrent_input = _logged_rec
'''

_src = open(SOURCE).read()
_marker = 'if __name__ == "__main__":'
if _marker not in _src:
    raise SystemExit("main marker not found")
PATCHED = _src.replace(_marker, INSERT + "\n" + _marker, 1)


def run_eval(name, checkpoint, extra):
    sys.argv = [
        "train_snn_dvs.py", "--root", DATA, "--eval-only",
        "--checkpoint", checkpoint, "--batch", "16", "--n-eval", "128",
        "--window-ms", "2000", "--pool", "4", "--hidden", "96",
        "--frac-cap", "7", "--v-bits", "16", "--seed", "0", "--eval-seed", "0",
    ] + extra
    ns = {"__name__": "__main__", "__file__": SOURCE}
    try:
        exec(compile(PATCHED, SOURCE, "exec"), ns)
    except SystemExit as exc:
        if exc.code not in (0, None):
            raise
    return summarize(name, ns["PROBE"])


def summarize(name, probe):
    out = {"arm": name}
    if probe["alif_a"]:
        arr = np.stack(probe["alif_a"], axis=0)
        neuron_mean = arr.mean(axis=(0, 1))
        within_std = arr.std(axis=0)
        out["alif"] = {
            "calls": int(arr.shape[0]),
            "shape_per_call": list(arr.shape[1:]),
            "mean": float(arr.mean()),
            "std": float(arr.std()),
            "max": float(arr.max()),
            "frac_positive": float(np.mean(arr > 0)),
            "neuron_mean_min": float(neuron_mean.min()),
            "neuron_mean_max": float(neuron_mean.max()),
            "neuron_mean_std": float(neuron_mean.std()),
            "mean_within_neuron_time_std": float(within_std.mean()),
        }
    if probe["ltc_beta"] is not None:
        b = probe["ltc_beta"]
        sp = np.stack(probe["ltc_spikes"], axis=0).mean(axis=0)
        out["ltc"] = {
            "count": int(b.size),
            "min": float(b.min()), "max": float(b.max()),
            "mean": float(b.mean()), "std": float(b.std()),
            "unique": int(np.unique(b).size),
            "spike_per_neuron_min": float(sp.min()),
            "spike_per_neuron_max": float(sp.max()),
            "spike_per_neuron_mean": float(sp.mean()),
            "spike_per_neuron_std": float(sp.std()),
        }
    if probe["rec_w"] is not None:
        out["rsnn"] = probe["rec_w"]
    return out


def probe_augmentation():
    class Fake:
        def __len__(self):
            return 11
        def __getitem__(self, i):
            x = np.zeros((4, 2, 32, 32), dtype=np.float32)
            x[:, 0, 0, 0] = 1.0
            x[:, 1, 1, 1] = 1.0
            return x, i % 11

    ds = T.SymmetryAugment(Fake(), 1.0, 1.0, seed=0)
    rows = []
    for i in range(len(ds)):
        x0, y0 = ds.base[i]
        x1, y1 = ds[i]
        on0 = np.argwhere(x0[:, 0] > 0)[0][1:].tolist()
        off0 = np.argwhere(x0[:, 1] > 0)[0][1:].tolist()
        on1 = np.argwhere(x1[:, 0] > 0)[0][1:].tolist()
        rows.append({
            "label_before": int(y0), "label_after": int(y1),
            "expected_after": T.HFLIP_LABELS.get(
                T.TIME_REVERSE_LABELS.get(int(y0), int(y0)),
                T.TIME_REVERSE_LABELS.get(int(y0), int(y0))),
            "on_before": on0, "off_before": off0, "on_after": on1,
            "on_count_before": float(x0[:, 0].sum()),
            "on_count_after": float(x1[:, 0].sum()),
            "off_count_before": float(x0[:, 1].sum()),
            "off_count_after": float(x1[:, 1].sum()),
        })
    return {
        "samples": len(rows),
        "time_reverse_prob": 1.0, "hflip_prob": 1.0,
        "expected_transforms": len(rows),
        "labels_changed": sum(r["label_before"] != r["label_after"] for r in rows),
        "label_map_matches": sum(r["label_after"] == r["expected_after"] for r in rows),
        "polarity_swapped": sum(r["off_count_before"] > 0 and r["on_count_after"] > 0
                                for r in rows),
        "x_mirrored": sum(bool(r["off_before"]) and
                          r["on_after"] == [r["off_before"][0], 31 - r["off_before"][1]]
                          for r in rows),
        "examples": rows,
    }


def main():
    os.chdir(HERE)
    report = {}
    report["rsnn"] = run_eval("rsnn", os.path.join(CKPT, "rsnn.pt"), ["--rsnn"])
    report["alif"] = run_eval("alif", os.path.join(CKPT, "alif.pt"), ["--alif"])
    report["ltc"] = run_eval("ltc", os.path.join(CKPT, "ltc.pt"), ["--ltc"])
    report["augmentation"] = probe_augmentation()
    path = os.path.join(HERE, "instrument_report.json")
    with open(path, "w") as fh:
        json.dump(report, fh, indent=2)
    print("=== INSTRUMENT REPORT ===")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
