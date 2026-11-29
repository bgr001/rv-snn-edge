# DVS verification vectors

`snn_dvs_vectors.h` is a generated C header for the core and HWPE software
harness. It was produced by `vectors/export_dvs.py` from the cached DVS Gesture
test subset, using the shipped h96 parameter header.

| Item | Value |
|---|---|
| Recordings | 11, one per class |
| Active steps | 2816 |
| Packed events | 361338 |
| Model header sha256 | 17f3c21008f66d6816c4ddd05ae54c54423c66f5617ba4d521152af13a19157c |
| Vector header sha256 | 518057a8f43914ce44c0ddd05ae54c54423c66f5617ba4d521152af13a19157c |

The header carries event streams, expected hidden states, output states, output
counts and predictions for the independent integer golden model. It is for
hardware and software verification only. It is not a training set, not a
validation set, and not an accuracy benchmark. Do not use it for model selection
or tune anything against its predictions.
