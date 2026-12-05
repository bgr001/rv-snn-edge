# DVS verification vectors

`snn_dvs_vectors.h` is a generated C header for the core and HWPE software
harness. It was produced by `vectors/export_dvs.py` from the cached DVS Gesture
test subset, using the shipped h96 parameter header. The expected states were
replayed from the packed event stream with `vectors/replay_dvs.py`.

| Item | Value |
|---|---|
| Recordings | 11, one per class |
| Active steps | 2816 |
| Packed events | 361338 |
| Model header sha256 | 17f3c21008f66d6816ecad3086b5456164064e38a602fb8ba5d551731908c883 |
| Vector header sha256 | efee4e23f3d9aa4b96f56c454935284a69bcca4fd94fb0c12380823ec648344b |

The header carries event streams, expected hidden states, output states, output
counts and predictions for the independent integer golden model. The exporter
keeps recorded duplicate events in the packed stream. The C bitmap and the Python
reference both deduplicate inside a step, and a replay with every event doubled
reproduces the same hidden states, output states, counts and predictions. The
padding output lane is accumulated but never thresholded, fired or counted. It
is for hardware and software verification only. It is not a training set, not a
validation set, and not an accuracy benchmark. Do not use it for model selection
or tune anything against its predictions.
